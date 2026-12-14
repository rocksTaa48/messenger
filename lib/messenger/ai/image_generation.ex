defmodule Messenger.Ai.ImageGeneration do
  alias Messenger.{Chats, Accounts, Storage}
  alias Messenger.Ai.OpenRouterClient
  alias Messenger.Accounts.Billing
  alias Messenger.ErrorSerializer
  alias Messenger.Storage
  require Logger

  # fallback reserve для неизвестных цен
  @default_reserve_usd Decimal.new("0.01")

  def start_generation(current_user, attrs) do
    Task.Supervisor.start_child(Messenger.TaskSupervisor, fn ->
      try do
        run_with_billing(current_user, attrs)
      rescue
        e ->
          Logger.error("Image generation crashed: " <> Exception.format(:error, e, __STACKTRACE__))
          fail_generation(current_user.id, attrs, {:crash, Exception.message(e)})
      end
    end)
  end

  defp run_with_billing(current_user, attrs) do
    image_ai_model = Map.fetch!(attrs, "image_ai_model")
    estimated_cost = estimate_cost(image_ai_model)
    generation_id = Ecto.UUID.generate()

    case Billing.reserve(current_user.id, self(), estimated_cost) do
      :ok ->
        do_run(current_user, attrs, %{
          generation_id: generation_id,
          estimated_cost: estimated_cost
        })

      {:error, :insufficient_funds} ->
        fail_generation(current_user.id, attrs, :insufficient_funds)

      other ->
        Logger.error("[ImageGeneration] unexpected reserve: #{inspect(other)}")
        fail_generation(current_user.id, attrs, :billing_unavailable)
    end
  catch
    :exit, reason ->
      Logger.error("[ImageGeneration] Billing.reserve exited: #{inspect(reason)}")
      fail_generation(current_user.id, attrs, :billing_unavailable)
  end

  defp do_run(current_user, attrs, runtime) do
    with {:ok, client_attrs} <- build_image_attrs(attrs),
         {:ok, %{binary: binary, media_type: media_type, usage: usage}} <-
           OpenRouterClient.call_image_generator(client_attrs) do
      case Storage.save_image(binary, media_type) do
        {:ok, image_ref} ->
          thumb_ref = make_thumbnail_or_fallback(binary, media_type, image_ref)
          successful_transaction(current_user, attrs, image_ref, thumb_ref, usage, runtime)

        {:error, reason} ->
          Logger.error("Failed to persist generated image: #{inspect(reason)}")
          fail_generation(current_user.id, attrs, {:storage_error, reason})
      end
    else
      {:error, reason} ->
        fail_generation(current_user.id, attrs, reason)
    end
  end

  defp successful_transaction(current_user, attrs, image_ref, thumb_ref, usage, runtime) do
    chat_id = Map.get(attrs, "chat_id")
    message_id = Map.get(attrs, "message_id")
    prompt = Map.get(attrs, "image_prompt")
    image_ai_model = Map.fetch!(attrs, "image_ai_model")

    real_cost = resolve_cost(usage, runtime.estimated_cost)

    result =
      try do
        {:ok, Accounts.finalize_transaction!(current_user.id, chat_id, %{
          type: :image,
          ai_model_id: image_ai_model.id,
          generation_id: runtime.generation_id,
          message_id: message_id,
          image_attrs: %{
            "storage_key" => image_ref.storage_key,
            "thumb_storage_key" => thumb_ref.storage_key,
            "metadata" => %{
              "prompt" => prompt,
              "media_type" => image_ref.media_type,
              "thumb_media_type" => thumb_ref.media_type,
              "thumb_height" => thumb_ref.height,
              "thumb_width" => thumb_ref.width,
              "model" => image_ai_model.openrouter_model_id,
              "ai_model_id" => image_ai_model.id,
              "usage" => usage
            }
          }
        }, real_cost)}
      rescue
        e ->
          Logger.error("[ImageGeneration] finalize failed: #{inspect(e)}")
          {:error, :finalize_failed}
      end

    case result do
      {:ok, {new_balance, chat_image_id}} ->
        Billing.commit(current_user.id, self(), new_balance)

        if message_id, do: Chats.mark_message_completed!(message_id)

        Phoenix.PubSub.broadcast(
          Messenger.PubSub,
          "user:#{current_user.id}:lobby",
          {:ai_image_done, %{
            chat_id: chat_id,
            message_id: message_id,
            image_url: thumb_ref.url,
            media_type: thumb_ref.media_type,
            image_height: thumb_ref.height,
            image_width: thumb_ref.width,
            chat_image_id: chat_image_id,
            image_ai_model_id: image_ai_model.id,
          }}
        )

      {:error, reason} ->
        fail_generation(current_user.id, attrs, reason)
    end
  end

  # --- Pricing ---

  defp estimate_cost(%{pricing_unit: unit, cost_per_unit: cost})
       when unit == "image" and not is_nil(cost),
       do: to_decimal(cost)

  defp estimate_cost(%{pricing_unit: unit, cost_per_unit: cost})
       when unit == "megapixel" and not is_nil(cost) do
    # worst case: 2 MP. Точное разрешение неизвестно до ответа.
    Decimal.mult(to_decimal(cost), Decimal.new(2))
  end

  defp estimate_cost(_), do: @default_reserve_usd

  defp resolve_cost(usage, fallback) do
    case get_in(usage || %{}, ["cost"]) do
      nil -> fallback
      c -> to_decimal(c)
    end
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

  defp make_thumbnail_or_fallback(binary, media_type, image_ref) do
    case Storage.save_thumbnail(binary, media_type) do
      {:ok, thumb_ref} -> thumb_ref
      {:error, reason} ->
        Logger.warning("Thumbnail failed, falling back to original: #{inspect(reason)}")
        image_ref
    end
  end

  defp fail_generation(user_id, attrs, reason) do
    chat_id = Map.get(attrs, "chat_id")
    message_id = Map.get(attrs, "message_id")

    Logger.error("Image generation error chat=#{chat_id} message_id=#{message_id}: #{inspect(reason)}")
    # Маркируем сообщение от оркестратора в базе ошибочным
    # да само сообщенеие получили, но генерация не состоялась, потому ошибка на сообщение вызывающее генерацию!
    text_error = ErrorSerializer.serialize(reason)

    if message_id, do: Chats.mark_message_error!(message_id, text_error)

    Phoenix.PubSub.broadcast(
      Messenger.PubSub,
      "user:#{user_id}:lobby",
      {:ai_image_error, %{
        chat_id: chat_id,
        message_id: message_id,
        reason: text_error
      }}
    )
  end

  defp build_image_attrs(attrs) do
    image_overrides = Map.get(attrs, "image_overrides", %{})

    base =
      %{
        "prompt" => Map.fetch!(attrs, "image_prompt"),
        "image_ai_model" => Map.fetch!(attrs, "image_ai_model").openrouter_model_id,
        "image_overrides" => %{
          resolution: Map.get(image_overrides, "resolution", "1K"),
          aspect_ratio: Map.get(image_overrides, "aspect_ratio", "1:1")
        }
      }

    # Добавляем референсное изображение если есть
    case Map.get(attrs, "reference_image") do
      nil ->
        {:ok, base}

      storage_key ->
        case Storage.get_reference_for_ai(storage_key) do
          {:ok, url} ->
            {:ok, Map.put(base, "input_references", [
              %{"type" => "image_url", "image_url" => %{"url" => url}}
            ])}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end
end