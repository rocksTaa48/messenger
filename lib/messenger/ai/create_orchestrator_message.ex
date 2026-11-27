defmodule Messenger.Ai.CreateOrchestratorMessage do
  alias Messenger.Ai.{Retry, OpenRouterClient, ImageGeneration, AiClient}
  alias Messenger.Accounts.Billing
  alias Messenger.Accounts
  alias Messenger.Chats
  alias Messenger.ErrorSerializer
  require Logger

  def start_generation(current_user, attrs) do
    Task.Supervisor.start_child(Messenger.TaskSupervisor, fn ->
      try do
        run_with_billing(current_user, attrs)
      rescue
        e ->
          Logger.error("Orchestrator generation prompt is crashed: " <> Exception.format(:error, e, __STACKTRACE__))
          send_error(
            current_user.id,
            Map.get(attrs, "chat_id"),
            Map.get(attrs, "request_id"),
            {:crash, Exception.message(e)}
          )
      end
    end)
  end

  defp run_with_billing(current_user, attrs) do
    ai_model = Map.fetch!(attrs, "ai_model")

    estimated_cost =
      AiClient.estimate_prompt_cost(%{
        ai_model: ai_model,
        ai_profile: Map.fetch!(attrs, "ai_profile"),
        context: Map.fetch!(attrs, "context"),
        summaries: "",
        content: Map.fetch!(attrs, "content")
      })

    generation_id = Ecto.UUID.generate()

    case Billing.reserve(current_user.id, self(), estimated_cost) do
      :ok ->
        do_run(current_user, attrs, %{generation_id: generation_id})

      {:error, :insufficient_funds} ->
        send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), :insufficient_funds)

      other ->
        Logger.error("[CreateOrchestrator] unexpected reserve: #{inspect(other)}")
        send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), :billing_unavailable)

    end
  catch
    :exit, reason ->
      Logger.error("[CreateOrchestrator] Billing.reserve exited: #{inspect(reason)}")
      send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), :billing_unavailable)

  end

  defp do_run(current_user, attrs, runtime) do
    ai_model = Map.fetch!(attrs, "ai_model")

    client_attrs = %{
      "content" => Map.fetch!(attrs, "content"),
      "context" => Map.fetch!(attrs, "context"),
      "ai_profile" => Map.fetch!(attrs, "ai_profile"),
      "ai_model" => ai_model.openrouter_model_id
    }

    case Retry.call(fn -> OpenRouterClient.call_orchestrator(client_attrs) end) do
      {:ok, %{content: raw_json_string, usage: usage}} ->
        case Jason.decode(raw_json_string) do
          {:ok, %{"prompt" => prompt}} ->
            successful_transaction(current_user, attrs, String.trim(prompt), usage, runtime)

          {:ok, _other} ->
            send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), :missing_prompt_key)
          {:error, _} ->
            send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), :invalid_json_content)
        end

      {:error, reason} ->
        send_error(current_user.id, Map.get(attrs, "chat_id"), Map.fetch!(attrs, "request_id"), reason)
    end
  end

  defp successful_transaction(current_user, attrs, content, usage, runtime) do
    ai_model = Map.fetch!(attrs, "ai_model")
    request_id = Map.fetch!(attrs, "request_id")
    chat_id = Map.get(attrs, "chat_id")
    image_ai_model = Map.fetch!(attrs, "image_ai_model")

    real_cost = AiClient.cost_from_usage(usage, ai_model)

    result =
      try do
        {:ok, Accounts.finalize_transaction!(current_user.id, chat_id, %{
          type: :orchestrator,
          ai_model_id: ai_model.id,
          request_id: request_id,
          generation_id: runtime.generation_id,
          content: content,
          usage: usage
        }, real_cost)}
      rescue
        e ->
          Logger.error("[CreateOrchestrator] finalize failed: #{inspect(e)}")
          {:error, :finalize_failed}
      end

    case result do
      {:ok, {new_balance, message_id}} ->
        Billing.commit(current_user.id, self(), new_balance)

        Chats.mark_message_completed!(request_id)

        Phoenix.PubSub.broadcast(
          Messenger.PubSub,
          "user:#{current_user.id}:lobby",
          {:ai_orchestrator_done, %{
            chat_id: chat_id,
            request_id: request_id,
            message_id: message_id,
            ai_model_id: ai_model.id
          }}
        )

        ImageGeneration.start_generation(current_user, %{
          "image_ai_model" => image_ai_model,
          "image_prompt" => content,
          "message_id" => message_id,
          "chat_id" => chat_id
        })

      {:error, reason} ->
        send_error(current_user.id, chat_id, request_id, reason)
    end
  end

  defp send_error(user_id, chat_id, request_id, reason) do
    Chats.mark_message_error!(request_id, generation_error(reason))
    Phoenix.PubSub.broadcast(
      Messenger.PubSub,
      "user:#{user_id}:lobby",
      {:ai_orchestrator_error,
        %{chat_id: chat_id, request_id: request_id, reason: ErrorSerializer.serialize(reason)}
      }
    )
  end

  defp generation_error(reason) do
    case reason do
      :insufficient_funds -> "Недостаточно средств для генерации изображения."
      :billing_unavailable -> "Сервис биллинга недоступен. Попробуйте позже."
      :finalize_failed -> "Ошибка при сохранении результата. Обратитесь в поддержку."
      {:http, 401} -> "Проблема с доступом к AI. Обратитесь в поддержку."
      {:http, 402} -> "Закончились кредиты на генерацию. Пополните баланс."
      {:http, 429} -> "Слишком много запросов. Подождите минуту."
      {:http, s} when s >= 500 -> "Сервис временно недоступен. Попробуйте позже."
      {:http, _} -> "Ошибка при обработке запроса."
      {:network_error, _} -> "Проблема с соединением."
      :rate_limited -> "Слишком много запросов."
      :empty_response -> "AI вернул пустой ответ."
      {:storage_error, _} -> "Не удалось сохранить изображение."
      _ -> "Произошла ошибка. Попробуйте позже."
    end
  end
end