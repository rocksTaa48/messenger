defmodule Messenger.Chats.MessageSender do
  alias Messenger.Chats
  alias Messenger.Storage
  alias Messenger.AiProfiles
  alias Messenger.Serializer
  alias Messenger.Chats.{ChatWorker, ChatImage}
  alias Messenger.Ai.{
    MessageStreaming,
    CreateSummaryForChat,
    CreateTitleForChat,
    CreateOrchestratorMessage,
    ImageGeneration
    }

  def create_message(current_user, data) do
    case Chats.ChatsBuilder.build_ai_profile(current_user, data) do
      nil ->
        {:error, "build profile error"}
      {:ok, %{ai_model: ai_model, image_session: image_session, ai_profile: ai_profile}} ->
        unless handle_session(image_session) do
          send_run(%{
            "user_id" => current_user.id,
            "user_status"         => current_user.status,
            "chat_id"             => data.chat_id,
            "temp_id"             => data.temp_id,
            "content"             => data.text,
            "is_audio"            => data.is_audio,
            "ai_profile"          => ai_profile,
            "ai_model"            => ai_model,
            "thumb_storage_key"   => data.thumb_storage_key,
            "image_width"         => data.image_width,
            "image_height"        => data.image_height
          })
        else
          send_orchestrator_run(current_user, %{
            "chat_id"             => data.chat_id,
            "temp_id"             => data.temp_id,
            "content"             => data.text,
            "is_audio"            => data.is_audio,
            "ai_profile"          => ai_profile,
            "ai_model"            => ai_model,
            "image_session"       => image_session,
            "thumb_storage_key"   => data.thumb_storage_key,
            "image_width"         => data.image_width,
            "image_height"        => data.image_height
          })
        end
    end
  end

  def retry_message(current_user, data) do
    with %{} = chat <- Chats.get_chat(current_user.id, data.chat_id),
         %{} = message <- Chats.get_message(data.message_id),
         {:ok, %{ai_model: ai_model, image_session: image_session, ai_profile: ai_profile}} <-
           Chats.ChatsBuilder.build_ai_profile(current_user, data) do
      serialized = Serializer.profile_for_api_serialize(ai_profile)

      Chats.mark_message_pending!(message.id)

      case message.role do
        "user" ->
          if chat.is_image_session do
            retry_orchestrator(current_user, chat, message, ai_model, serialized, image_session, data.temp_id)
          else
            trigger_stream(current_user, chat, message, ai_model, serialized, data.temp_id)
          end

        "assistant" ->
          retry_image(current_user, chat, message, image_session)
      end

      {:ok, %{chat: chat, message: message}}
    else
      nil -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp retry_orchestrator(current_user, chat, user_msg, ai_model, serialized_profile, image_session, temp_id) do
    CreateOrchestratorMessage.start_generation(current_user, %{
      "chat_id" => chat.id,
      "ai_model" => AiProfiles.get_default_system_ai_model("orchestrator"), # AI_MODEL больше не нужна! Провести рефакторинг!
      "ai_profile" => serialized_profile,
      "image_ai_model" => AiProfiles.get_ai_model(image_session.ai_model_id),
      "image_overrides" => image_session.overrides || %{},
      "context" => Chats.get_orchestrator_context(chat.id),
      "content" => user_msg.content,
      "temp_id" => temp_id,
      "request_id" => user_msg.id
    })
  end

  defp retry_image(current_user, chat, assistant_msg, image_session) do
    reference_image =
      case assistant_msg.metadata do
        %{"edit" => true, "input_reference_id" => ref_id} when is_binary(ref_id) ->
          case Chats.get_image_by_thumb_storage_key(ref_id) do
            %ChatImage{thumb_storage_key: key} ->
              key
            nil ->
              nil
          end
        _ ->
          nil
      end

    ImageGeneration.start_generation(current_user, %{
      "image_ai_model" => AiProfiles.get_ai_model(image_session.ai_model_id),
      "image_overrides" => image_session.overrides || %{},
      "image_prompt" => assistant_msg.content,
      "message_id" => assistant_msg.id,
      "chat_id" => chat.id,
      "reference_image" => reference_image
    })
  end

  defp send_run(attrs) do
    ai_model = Map.fetch!(attrs, "ai_model")
    ai_profile = Map.fetch!(attrs, "ai_profile")
    user_id = Map.fetch!(attrs, "user_id")
    user_status = Map.fetch!(attrs, "user_status")
    chat_id = Map.get(attrs, "chat_id")
    content = Map.get(attrs, "content")
    is_audio = Map.get(attrs, "is_audio")
    temp_id = Map.get(attrs, "temp_id")
    thumb_storage_key = Map.get(attrs, "thumb_storage_key", nil)
    thumb_width = Map.get(attrs, "image_width")
    thumb_height = Map.get(attrs, "image_height")

    naming_ai_profile =  AiProfiles.get_default_system_user_ai_profile("naming", user_status)
    serialized_ai_profile = Serializer.profile_for_api_serialize(ai_profile)
    overrides = ai_profile |> Map.take([:temperature, :top_p, :presence_penalty, :frequency_penalty])

    complete_attrs = %{
      "ai_model_id" => ai_model.id,
      "chat_id" => chat_id,
      "content" => content,
      "overrides" => overrides,
      "user_id" => user_id,
      "is_audio" => is_audio,
      "thumb_storage_key" => thumb_storage_key,
      "thumb_width" => thumb_width,
      "thumb_height" => thumb_height
    }

    case Chats.create_user_message(complete_attrs) do
      {:error, _failed_step, _failed_value, _changesets} ->
        {:error, IO.inspect(_changesets, label: "db_insert_failed")}

      {:ok, %{chat: chat, message: message}} ->
        # Если чата в вызове небыло, то стартуем нейминг, так как пишем в новом чате
        unless chat_id do
          CreateTitleForChat.start_generation(%{
            "user_id" => user_id,
            "chat_id" => chat.id,
            "ai_model" => AiProfiles.get_default_system_ai_model("title"),
            "ai_profile" => naming_ai_profile,
            "content" => message.content
          })
        end
        # Собираем контекст суммаризация и предыдушие сообщения
        summaries = Chats.get_summaries(chat.id)
        context = Chats.get_ai_context(chat.id)
        reference_image =
          case message.metadata do
            %{"thumb_storage_key" => storage_key} when is_binary(storage_key) ->
              case Chats.get_image_by_thumb_storage_key(storage_key) do
                %ChatImage{thumb_storage_key: key} ->
                  key
                nil ->
                  nil
              end
            _ ->
              nil
          end

        case ChatWorker.start_generation(%{
          chat_id: chat.id,
          user_id: user_id,
          ai_model: ai_model,
          ai_profile: serialized_ai_profile,
          context: context,
          summaries: summaries,
          content: build_stream_content(message, reference_image),
          temp_id: temp_id,
          request_id: message.id
        }) do
          {:ok, _pid} ->
            :ok

          {:error, :already_generating} ->
            Phoenix.PubSub.broadcast(
              Messenger.PubSub,
              "user:#{user_id}:lobby",
              {:ai_stream_error, %{chat_id: chat.id, ai_model_id: ai_model.id, reason: :already_generating}}
            )
        end
        {:ok, %{chat: chat, message: message}}
    end
  end

  defp send_orchestrator_run(current_user, attrs) do
    ai_model = Map.fetch!(attrs, "ai_model")
    ai_profile = Map.fetch!(attrs, "ai_profile")
    image_ai_model_id = Map.fetch!(attrs, "image_session").ai_model_id
    image_overrides = Map.get(attrs, "image_session").overrides
    chat_id = Map.get(attrs, "chat_id")
    content = Map.get(attrs, "content")
    is_audio = Map.get(attrs, "is_audio")
    temp_id = Map.get(attrs, "temp_id")
    thumb_storage_key = Map.get(attrs, "thumb_storage_key", nil)
    thumb_width = Map.get(attrs, "image_width")
    thumb_height = Map.get(attrs, "image_height")

    naming_ai_profile =  AiProfiles.get_default_system_user_ai_profile("naming", current_user.status)
    serialized_ai_profile = Serializer.profile_for_api_serialize(ai_profile)
    overrides = ai_profile |> Map.take([:temperature, :top_p, :presence_penalty, :frequency_penalty])

    complete_attrs = %{
      "ai_model_id" => ai_model.id,
      "chat_id" => chat_id,
      "content" => content,
      "overrides" => overrides,
      "user_id" => current_user.id,
      "is_audio" => is_audio,
      "image_ai_model_id" => image_ai_model_id,
      "is_image_session" => true,
      "image_overrides" => image_overrides,
      "thumb_storage_key" => thumb_storage_key,
      "thumb_width" => thumb_width,
      "thumb_height" => thumb_height
    }

    case Chats.create_user_message(complete_attrs) do
      {:error, failed_step, failed_value, _changesets} ->
        {:error, IO.inspect({failed_step, failed_value}, label: "db_failed_reason")}

      {:ok, %{chat: chat, message: message}} ->
        # Если чата в вызове небыло, то стартуем нейминг, так как пишем в новом чате
        unless chat_id do
          CreateTitleForChat.start_generation(%{
            "user_id" => current_user.id,
            "chat_id" => chat.id,
            "ai_model" => AiProfiles.get_default_system_ai_model("title"),
            "ai_profile" => naming_ai_profile,
            "content" => message.content
          })
        end

        # Собираем контекст
        context = Chats.get_orchestrator_context(chat.id)
        image_ai_model = AiProfiles.get_ai_model(image_ai_model_id)
        content = build_user_content(message.content, message.metadata["thumb_storage_key"])

        CreateOrchestratorMessage.start_generation(current_user, %{
          "chat_id" => chat.id,
          "ai_model" => AiProfiles.get_default_system_ai_model("orchestrator"), # AI_MODEL больше не нужна! Провести рефакторинг!
          "ai_profile" => serialized_ai_profile,
          "image_ai_model" => image_ai_model,
          "image_overrides" => image_overrides,
          "context" => context,
          "content" => content,
          "temp_id" => temp_id,
          "request_id" => message.id
        })
        {:ok, %{chat: chat, message: message}}
    end
  end

  defp trigger_stream(current_user, chat, message, ai_model, serialized_ai_profile, temp_id) do
    summaries = Chats.get_summaries(chat.id)
    context = Chats.get_ai_context(chat.id)
    reference_image =
      case message.metadata do
        %{"thumb_storage_key" => storage_key} when is_binary(storage_key) ->
          case Chats.get_image_by_thumb_storage_key(storage_key) do
            %ChatImage{thumb_storage_key: key} ->
              key
            nil ->
              nil
          end
        _ ->
          nil
      end

    case ChatWorker.start_generation(%{
      chat_id: chat.id,
      user_id: current_user.id,
      ai_model: ai_model,
      ai_profile: serialized_ai_profile,
      context: context,
      summaries: summaries,
      content: build_stream_content(message, reference_image),
      temp_id: temp_id,
      request_id: message.id
    }) do
      {:ok, _pid} ->
        :ok

      {:error, :already_generating} ->
        Phoenix.PubSub.broadcast(
          Messenger.PubSub,
          "user:#{current_user.id}:lobby",
          {:ai_stream_error, %{chat_id: chat.id, ai_model_id: ai_model.id, reason: :already_generating}}
        )
    end

    start_summary(current_user.id, current_user.status, ai_model, chat.id, chat.summarized_up_to_message_id)
  end

  defp start_summary(user_id, user_status, ai_model, chat_id, summarized_up_to_message_id) do
    count = Chats.count_pairs_for_summary(chat_id, summarized_up_to_message_id)
    # Если пар :user\:assistant более 10, тоесть 20 сообщений, то включаем суммаризацию
    if count >= 10 do
      # получаем системный профиль для суммаризатора
      ai_profile =  AiProfiles.get_default_system_user_ai_profile("summary", user_status)
      # get_messages_for_summary/2 отдает не только последние сообщения от summarized_up_to_message_id,
      # но и старый summary что бы его не забыть.
      summary_context = Chats.get_messages_for_summary(chat_id, summarized_up_to_message_id)

      case summary_context do
        {:ok, %{context: [], last_msg_id: nil}} ->
          :ok
        {:ok, %{context: context, last_msg_id: last_msg_id}} ->
          CreateSummaryForChat.start_generation(%{
            "user_id" => user_id,
            "chat_id" => chat_id,
            "ai_model" => AiProfiles.get_default_system_ai_model("summary"),
            "ai_profile" => ai_profile,
            "context" => context,
            "last_msg_id" => last_msg_id
          })
        {:error, _} ->
          :ok
      end
    end
  end

  defp handle_session(session) when session in [%{}, nil, false], do: false
  defp handle_session(%{} = session), do: true

  defp build_user_content(text, attached_image_id) do
    data =
      %{"text" => text || ""}
      |> maybe_put_attachment(attached_image_id)

    Jason.encode!(data)
  end

  defp maybe_put_attachment(data, nil), do: data
  defp maybe_put_attachment(data, ""), do: data
  defp maybe_put_attachment(data, image_id), do: Map.put(data, "attached_image_id", image_id)

  defp build_stream_content(message, nil) do
    [%{"type" => "text", "text" => message.content || ""}]
  end

  defp build_stream_content(message, storage_key) do
    case Storage.get_reference_for_ai(storage_key) do
      {:ok, url} ->
        [
          %{"type" => "text", "text" => message.content || ""},
          %{"type" => "image_url", "image_url" => %{"url" => url}}
        ]

      {:error, _} ->
        [%{"type" => "text", "text" => message.content || ""}]
    end
  end
end