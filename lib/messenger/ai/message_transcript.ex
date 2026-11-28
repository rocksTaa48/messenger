defmodule Messenger.Ai.MessageTranscript do
  alias Messenger.Ai.{Retry, OpenRouterClient}
  alias Messenger.AiProfiles
  alias Messenger.Chats
  alias Messenger.Accounts
  alias Messenger.Serializer
  alias Messenger.Accounts.Billing
  require Logger

  @fallback_seconds 10   # если фронт не прислал и base64 пустой

  def start_generation(current_user, attrs) do
    IO.inspect(attrs, label: "DATA FOR MESSAGE TRANSCRIPT")
    Task.Supervisor.start_child(Messenger.TaskSupervisor, fn ->
      run_with_billing(current_user, attrs)
    end)
  end

  # --- Billing wrapper ---

  defp run_with_billing(current_user, attrs) do
    ai_transcript_model = AiProfiles.get_ai_model(attrs.ai_transcript_model_id)
    seconds = resolve_duration(attrs.duration_seconds, attrs.base64)
    estimated_cost = estimate_cost(ai_transcript_model, seconds)
    generation_id = Ecto.UUID.generate()

    case Billing.reserve(current_user.id, self(), estimated_cost) do
      :ok ->
        do_run(current_user, attrs, %{
          ai_transcript_model: ai_transcript_model,
          duration_seconds: seconds,
          estimated_cost: estimated_cost,
          generation_id: generation_id
        })

      {:error, :insufficient_funds} ->
        send_error_to_lobby(current_user.id, attrs.chat_id, :insufficient_funds)

      other ->
        Logger.error("[MessageTranscript] unexpected reserve: #{inspect(other)}")
        send_error_to_lobby(current_user.id, attrs.chat_id, :billing_unavailable)
    end
  catch
    :exit, reason ->
      Logger.error("[MessageTranscript] Billing.reserve exited: #{inspect(reason)}")
      send_error_to_lobby(current_user.id, attrs.chat_id, :billing_unavailable)
  end

  # --- Основной поток ---

  defp do_run(current_user, attrs, runtime) do
    client_attrs = %{
      "base64" => attrs.base64,
      "format" => attrs.format,
      "ai_transcript_model" => runtime.ai_transcript_model.openrouter_model_id
    }

    action = Retry.call(fn -> OpenRouterClient.call_transcript(client_attrs) end)

    case action do
      {:ok, %{content: content, usage: usage}} ->
        successful_transaction(current_user, attrs, content, usage, runtime)

      {:error, reason} ->
        send_error_to_lobby(current_user.id, attrs.chat_id, reason)
    end
  end

  defp successful_transaction(current_user, attrs, content, usage, runtime) do
    chat_id = attrs.chat_id
    temp_id = attrs.temp_id

    # Реальная стоимость из usage (Whisper возвращает usage.cost), иначе оценка
    real_cost =
      case Map.get(usage, "cost") do
        nil -> runtime.estimated_cost
        c -> c
      end

    # Списание + БД, атомарно. Возвращает {new_balance, nil} для whisper
    result =
      try do
        {:ok, Accounts.finalize_transaction!(current_user.id, chat_id, %{
          type: :whisper,
          ai_model_id: runtime.ai_transcript_model.id,
          generation_id: runtime.generation_id,
          seconds: runtime.duration_seconds
        }, real_cost)}
      rescue
        e ->
          Logger.error("[MessageTranscript] finalize failed: #{inspect(e)}")
          {:error, :finalize_failed}
      end

    case result do
      {:ok, {new_balance, _message_id}} ->
        Billing.commit(current_user.id, self(), new_balance)

        # Создать user message + запустить ChatWorker для LLM
        case Chats.MessageSender.create_message(current_user, %{
          attrs | text: content, base64: nil, format: nil
        }) do
          {:ok, %{chat: chat, message: message}} ->
            serialized_image_session = if chat.is_image_session do
              image_chat = Chats.get_chat(current_user.id, chat.id)
              Serializer.image_session_serialize(image_chat.image_session)
            else
              %{}
            end
            Phoenix.PubSub.broadcast(
              Messenger.PubSub,
              "user:#{current_user.id}:lobby",
              {:ai_transcript_done, %{
                temp_id: temp_id,
                chat_id: chat.id,
                message_id: message.id,
                is_audio: true,
                text: message.content,
                ai_model_id: to_string(chat.ai_model_id),
                is_image_session: chat.is_image_session || false,
                profile_overrides: chat.profile_overrides,
                image_session: serialized_image_session
              }}
            )

          {:error, changeset} ->
            send_error_to_lobby(current_user.id, chat_id, "DB error: #{inspect(changeset.errors)}")
        end

      {:error, reason} ->
        send_error_to_lobby(current_user.id, chat_id, reason)
    end
  end

  # --- Helpers ---

  defp estimate_cost(%{cost_per_unit: nil}, _seconds), do: Decimal.new(0)

  defp estimate_cost(%{cost_per_unit: cps}, seconds) do
    Decimal.mult(to_decimal(cps), Decimal.new(seconds))
  end

  defp resolve_duration(sec, _base64) when is_integer(sec) and sec > 0, do: sec
  defp resolve_duration(_, nil), do: @fallback_seconds
  defp resolve_duration(_, ""), do: @fallback_seconds
 # Fallback если не придут секунды
  defp resolve_duration(nil, base64) when is_binary(base64) do
    binary_size = div(byte_size(base64) * 3, 4)
    max(1, div(binary_size, 8_000))
  end

  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(i) when is_integer(i), do: Decimal.new(i)
  defp to_decimal(f) when is_float(f), do: Decimal.from_float(f)
  defp to_decimal(s) when is_binary(s) do
    case Decimal.parse(s) do
      {d, _} -> d
      :error -> Decimal.new(0)
    end
  end

  # --- Error handling ---

  defp send_error_to_lobby(user_id, chat_id, reason) do
    Logger.error("AI transcription error for chat #{chat_id}: #{inspect(reason)}")
    user_message = translate_error(reason)

    Phoenix.PubSub.broadcast(
      Messenger.PubSub,
      "user:#{user_id}:lobby",
      {:ai_transcript_error, %{chat_id: chat_id, reason: user_message}}
    )
  end

  defp translate_error(reason) do
    case reason do
      :insufficient_funds -> "Недостаточно средств для транскрипции."
      :billing_unavailable -> "Сервис биллинга недоступен. Попробуйте позже."
      :finalize_failed -> "Ошибка при сохранении транскрипции."
      {:http, 401} -> "Проблема с доступом к AI. Обратитесь в поддержку."
      {:http, 429} -> "Слишком много запросов. Подождите минуту и попробуйте снова."
      {:http, s} when s >= 500 -> "Сервис временно недоступен. Попробуйте позже."
      {:http, _} -> "Ошибка при обработке запроса."
      {:network_error, _} -> "Проблема с соединением. Проверьте интернет."
      :rate_limited -> "Слишком много запросов. Подождите минуту."
      :empty_response -> "AI вернул пустой ответ. Попробуйте еще раз."
      _ -> "Произошла ошибка. Попробуйте позже."
    end
  end
end