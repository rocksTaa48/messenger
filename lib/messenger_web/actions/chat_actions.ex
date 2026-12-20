defmodule MessengerWeb.Actions.ChatActions do
  import Phoenix.Channel, only: [push: 3]
  import Phoenix.Socket, only: [assign: 3]
  alias Messenger.Ai.MessageStreaming
  alias Messenger.Chats
  alias Messenger.Chats.ChatWorker
  alias Messenger.AiProfiles
  alias Messenger.Serializer
  alias Messenger.Chats.PayloadParams

  @doc"""
  NEW:                Функция 'click_new' подготавливает нам создание нового чата
  """
  def handle_in("click_new", payload, socket) do
    current_user = socket.assigns.current_user
    ai_models = AiProfiles.get_all_users_ai_models()

    with {:ok, data} <-
           PayloadParams.build(payload),
         {:ok, %{ai_model: ai_model, image_session: image_session, ai_profile: ai_profile}} <-
           Chats.ChatsBuilder.build_ai_profile(current_user, data) do
      formatted_ai_models = Enum.map(ai_models, &Serializer.ai_model_serialize/1)
      formatted_user_ai_model = Serializer.ai_model_serialize(ai_model)
      formatted_user_ai_profile = Serializer.ai_profile_serialize(ai_profile)
      formatted_image_session = Serializer.image_session_serialize(image_session)
      profile_overrides = ai_profile |> Map.take([:temperature, :top_p, :presence_penalty, :frequency_penalty])

      IO.inspect(ai_model, label: "INSPECT AI MODEL NEW CHAT")
      IO.inspect(image_session, label: "INSPECT IMAGE_SESSION NEW CHAT")
      IO.inspect(ai_profile, label: "INSPECT AI_PROFILE NEW CHAT")

      new_state = socket.assigns.state
                  |> Map.put("active_chat", nil)
                  |> Map.put("ai_model", formatted_user_ai_model)
                  |> Map.put("ai_models", formatted_ai_models)
                  |> Map.put("ai_profile", formatted_user_ai_profile)
                  |> Map.put("profile_overrides", profile_overrides)
                  |> Map.put("image_session", formatted_image_session)
      push(socket, "sync", new_state)

      {:reply, :ok, assign(socket, :state, new_state)}
    else
      nil -> {:reply, {:error, :chat_not_found}, socket}
      {:error, reason} -> {:reply, {:error, reason}, socket}
    end
  end

  @doc"""
  SHOW:               Функция 'click_open' открывает чат и показывает нам его содержимое
  """
  def handle_in("click_open", payload, socket) do
    current_user = socket.assigns.current_user
    ai_models = AiProfiles.get_all_users_ai_models()

    with {:ok, data} <-
           PayloadParams.build(payload),
         {:ok, %{ai_model: ai_model, image_session: image_session, ai_profile: ai_profile}} <-
           Chats.ChatsBuilder.build_ai_profile(current_user, data) do
      chat = if data.chat_id, do: Chats.get_chat(current_user.id, data.chat_id), else: nil

      messages = Chats.get_chat_messages(chat.id, current_user.id)
      serialized_messages = Enum.map(messages, &Serializer.message_serialize(&1, chat))
      formatted_ai_models = Enum.map(ai_models, &Serializer.ai_model_serialize/1)
      formatted_user_ai_model = Serializer.ai_model_serialize(ai_model)
      formatted_user_ai_profile = Serializer.ai_profile_serialize(ai_profile)
      formatted_image_session = Serializer.image_session_serialize(image_session)
      new_state = socket.assigns.state
                  |> Map.put("ai_model", formatted_user_ai_model)
                  |> Map.put("ai_models", formatted_ai_models)
                  |> Map.put("ai_profile", formatted_user_ai_profile)
                  |> Map.put("active_chat", %{
        "id" => chat.id,
        "group_id" => chat.group_id,
        "profile_overrides" => chat.profile_overrides,
        "ai_model_id" => to_string(ai_model.id),
        "is_image_session" => chat.is_image_session || false,
        "messages" => serialized_messages,
        "has_more_messages" => length(serialized_messages) >= 15
      })
                  |> Map.put("image_session", formatted_image_session)
      push(socket, "sync", new_state)
      {:reply, :ok, assign(socket, :state, new_state)}
    else
      nil -> {:reply, {:error, :chat_not_found}, socket}
      {:error, reason} -> {:reply, {:error, reason}, socket}
    end
  end

  @doc"""
  LOAD_MORE_MESSAGES функция ленивой подгрузки сообшений из истории
  """
  def handle_in("load_more_messages", payload, socket) do
    current_user = socket.assigns.current_user
    current_active_chat = socket.assigns.state["active_chat"]
    current_messages = current_active_chat["messages"]
    chat_id = String.to_integer(payload["chat_id"])
    chat = if chat_id, do: Chats.get_chat(current_user.id, chat_id), else: nil

    case List.first(current_messages) do
      nil ->
        {:noreply, socket}

      oldest_message ->
        # Берем курсор из первого (самого старого) сообщения
        cursor = oldest_message["cursor_timestamp"]

        # Преобразуем строку в DateTime
        cursor_dt = case DateTime.from_iso8601(cursor) do
          {:ok, dt, _} -> dt
          _ -> nil
        end

        older_messages = Chats.get_chat_messages(chat_id, current_user.id, 15, cursor_dt)
        formatted_older = Enum.map(older_messages, &Serializer.message_serialize(&1, chat))

        if Enum.empty?(formatted_older) do
          new_active_chat = Map.put(current_active_chat, "has_more_messages", false)
          new_state = Map.put(socket.assigns.state, "active_chat", new_active_chat)
          push(socket, "sync", new_state)
          {:reply, :ok, assign(socket, :state, new_state)}
        else
          updated_messages = formatted_older ++ current_messages

          new_active_chat = current_active_chat
                            |> Map.put("messages", updated_messages)
                            |> Map.put("has_more_messages", length(formatted_older) >= 15)

          new_state = Map.put(socket.assigns.state, "active_chat", new_active_chat)
          push(socket, "sync", new_state)
          {:reply, :ok, assign(socket, :state, new_state)}
        end
    end
  end

  @doc"""
  CREATE_MESSAGE:    Мультифункция создает чат и сообщение в нем от пользователя
  """
  def handle_in("click_submit_message", payload, socket) do
    current_user = socket.assigns.current_user
    with {:ok, data} <- PayloadParams.build(payload),
         {:ok, %{chat: chat, message: message} } <- Chats.MessageSender.create_message(current_user, data) do
      serialized_image_session = if chat.is_image_session do
        image_chat = Chats.get_chat(current_user.id, chat.id)
        Serializer.image_session_serialize(image_chat.image_session)
      else
        %{}
      end
      {:reply, {:ok, %{
        "group_id" => chat.group_id, # Что бы при выходе < назад не падать в ебеня
        "chat_id" => chat.id, # Что бы знать что за чат вообще
        "message_id" => message.id, # Отдать реальный айдишник сообщения
        "ai_model_id" => to_string(chat.ai_model_id),
        "profile_overrides" => chat.profile_overrides,
        "is_image_session" => chat.is_image_session || false,
        "image_session" => serialized_image_session,
      }},socket}
    else
      nil -> {:reply, {:error, :chat_not_found}, socket}
      {:error, reason} -> {:reply, {:error, reason}, socket}
    end
  end

  @doc"""
  HAND_RETRY_SEND_MESSAGE:     Ручная переотправка сообщения пользователем
  """
  def handle_in("click_retry_message", payload, socket) do
    current_user = socket.assigns.current_user
    with {:ok, data} <- PayloadParams.build(payload),
         {:ok, %{chat: chat, message: message} } <- Chats.MessageSender.retry_message(current_user, data) do
      {:reply, {:ok, %{
        "group_id" => chat.group_id,
        "chat_id" => chat.id,
        "message_id" => message.id,
        "ai_model_id" => to_string(chat.ai_model_id),
        "profile_overrides" => chat.profile_overrides
      }}, socket}
    else
      {:error, reason} ->
        Logger.warning("retry_message failed: #{inspect(reason)}")
        {:reply, {:error, %{reason: to_string(reason)}}, socket}
    end
  end

  @doc"""
  ABORTED_MESSAGE:    Функция останавливает генерацию ответа AI
  """
  def handle_in("click_stop_streaming", payload, socket) do
    current_user = socket.assigns.current_user
    chat_id = Map.get(payload, "chat_id")
    ai_models = AiProfiles.get_all_users_ai_models()
    chat = if chat_id, do: Chats.get_chat(current_user.id, chat_id), else: nil
    action =
      case chat do
        nil ->
          {:reply, {:error, %{reason: "failed_to_process_message"}}, socket}
        existing_chat ->
          ChatWorker.cancel_generation(chat.id)
      end
    {:reply, :ok, socket}
  end

  @doc"""
  UPDATE_CHAT:                Мультифункция обновляет чат сраружи
  """
  def handle_in("click_update_chat", payload, socket) do
    current_user = socket.assigns.current_user

    with {:ok, data} <-
           PayloadParams.build(payload),
         {:ok, updated_chat} <-
           execute_action(current_user.id, data) do
      options = if data.group_id, do: %{"group_id" => data.group_id}, else: %{}
      updated_chats = Chats.list_user_chats(current_user.id, options: options)
      formatted_chats = Enum.map(updated_chats, &Serializer.chat_serialize/1)
      has_more = length(formatted_chats) >= 15

      new_state =
        socket.assigns.state
        |> Map.put("has_more_chats", has_more)
        |> Map.put("chats_list", formatted_chats)

      push(socket, "sync", new_state)
      {:reply, :ok, assign(socket, :state, new_state)}
    else
      nil -> {:reply, {:error, :chat_not_found}, socket}
      {:error, reason} -> {:reply, {:error, reason}, socket}
    end
  end


  @doc"""
  UPDATE_CHAT:                Мультифункция обновляет чат когда юзер внутри
  """
  def handle_in("click_update_chat_insight", payload, socket) do
    current_user = socket.assigns.current_user
    with {:ok, data} <-
           PayloadParams.build(payload),
         {:ok, result} <-
           Chats.update_chat(data.chat_id, current_user.id, %{
             ai_model_id: data.ai_model_id,
             profile_overrides: data.profile_overrides,
             image_ai_model_id: data.image_ai_model_id
           }) do
      updated_chat = result.chat
      updated_image_session = Map.get(result, :image_session)

      messages = Chats.get_chat_messages(updated_chat.id, current_user.id)
      serialized_messages = Enum.map(messages, &Serializer.message_serialize(&1, updated_chat))
      serialized_image_session =
        if updated_chat.is_image_session do
          Serializer.image_session_serialize(updated_image_session)
        else
          %{}
        end
      new_state = socket.assigns.state
                  |> Map.put("active_chat", %{
        "id" => updated_chat.id,
        "title" => updated_chat.title,
        "group_id" => updated_chat.group_id,
        "ai_model_id" => to_string(updated_chat.ai_model_id),
        "profile_overrides" => updated_chat.profile_overrides,
        "messages" => serialized_messages,
        "has_more_messages" => length(serialized_messages) >= 15,
        "is_image_session" => updated_chat.is_image_session || false
      })
                  |> Map.put("image_session", serialized_image_session)

      push(socket, "sync", new_state)
      # Сохраняем обновленное состояние в процессе сокета
      {:reply, :ok, assign(socket, :state, new_state)}
    else
      nil -> {:reply, {:error, :chat_not_found}, socket}
      {:error, reason} -> {:reply, {:error, reason}, socket}
    end
  end

  @doc """
  Это функция пагинации, при скролинге и долистывании до таргета, с фронта прилетает запрос, после которого мы отдаем
  еще одну страницу чатов, что убережет нас от подгрузки тысяч чатов за раз, что уронит фронт.
  """
  def handle_in("load_more_chats", payload, socket) do
    current_user = socket.assigns.current_user
    current_chats_list = socket.assigns.state["chats_list"]
    group_id = Map.get(payload, "group_id")

    options = case group_id do
      nil -> %{}
      id  -> %{"group_id" => id}
    end

    case List.last(current_chats_list) do
      nil ->
        {:noreply, socket}

      last_chat ->
        # Достаем таймстамп-курсор
        cursor = last_chat["cursor_timestamp"]

        # Вызываем контекст (limit = 15)
        next_chats = Chats.list_user_chats(current_user.id, limit: 15, before_cursor: cursor, options: options)
        formatted_next = Enum.map(next_chats, &Serializer.chat_serialize/1)

        if Enum.empty?(formatted_next) do
          new_state = Map.put(socket.assigns.state, "has_more_chats", false)
          push(socket, "sync", new_state)
          {:reply, :ok, assign(socket, :state, new_state)}
        else
          # Склеиваем массивы чатов
          updated_chats_list = current_chats_list ++ formatted_next

          new_state = socket.assigns.state

                      |> Map.put("chats_list", updated_chats_list)
                      |> Map.put("has_more_chats", length(formatted_next) >= 15)

          # Синхронизируем фронтенд
          push(socket, "sync", new_state)
          {:reply, :ok, assign(socket, :state, new_state)}
        end
    end
  end

  @doc"""
  ---------------------ПОДРАЗДЕЛ ОПЕРАЦИЙ С ГРУППАМИ (ПАПКАМИ) ЧАТОВ----------------------------
  """

  @doc"""
  SHOW_GROUP_CHATS:               Функция 'chat:click_go_to_group' показывает чаты конкретной группы
  """
  def handle_in("click_go_to_group", %{"group_id" => group_id}, socket) do
    current_user = socket.assigns.current_user
    chats = Chats.list_user_chats(current_user.id, options: %{"group_id" => group_id})

    formatted_chats =
      case chats do
        {:error, _} -> []
        chts -> Enum.map(chts, &Serializer.chat_serialize/1)
      end

    new_state =
      socket.assigns.state

      |> Map.put("group_id", group_id)
      |> Map.put("chats_list", formatted_chats)

    push(socket, "sync", new_state)
    {:reply, :ok, assign(socket, :state, new_state)}
  end


  @doc"""
  CREATE_CHAT_GROUP:              Функция 'chat:click_submit_chat_group' создаем группу для чатов
  """
  def handle_in("click_submit_chat_group", %{"title" => title}, socket) do
    current_user = socket.assigns.current_user

    case Chats.create_group(%{user_id: current_user.id, title: title}) do
      {:ok, _new_group} ->
        updated_groups = Chats.list_user_groups(current_user.id)
        formatted_groups = Enum.map(updated_groups, &Serializer.group_serialize/1)

        new_state =
          socket.assigns.state

          |> Map.put("groups", formatted_groups)

        # Отправляем синхронизацию на фронтенд
        push(socket, "sync", new_state)
        {:reply, :ok, assign(socket, :state, new_state)}

      # Ловим стандартную ошибку
      {:error, _changeset} ->
        {:reply, {:error, %{reason: "database_error"}}, socket}
    end
  end


  @doc"""
  UPDATE_CHAT_GROUP:              Функция обновляет группу для чатов, меняем название :UPDATE_TITLE
  """
  def handle_in("click_update_group", %{"group_id" => group_id, "title" => title, "action" => "update_title"}, socket) do
    current_user = socket.assigns.current_user

    case Chats.update_group(group_id, current_user.id, %{title: title}) do
      {:ok, _group} ->
        updated_groups = Chats.list_user_groups(current_user.id)
        formatted_groups = Enum.map(updated_groups, &Serializer.group_serialize/1)
        new_state = socket.assigns.state

                    |> Map.put("groups", formatted_groups )

        # Шлем обновленный монолит-стейт во фронтенд
        push(socket, "sync", new_state)

        # Сохраняем обновленное состояние в процессе сокета
        {:reply, :ok, assign(socket, :state, new_state)}
      {:error, _changeset} ->
        {:reply, {:error, %{reason: "failed_to_update_group"}}, socket}
    end
  end

  @doc"""
  UPDATE_CHAT_GROUP:              Функция обновляет группу, добавляя туда чат :ADD
  """
  def handle_in("click_update_chat_group", %{"chat_id" => chat_id, "group_id" => group_id, "action" => "add"}, socket) do
    current_user = socket.assigns.current_user
    case Chats.add_chat_to_group(chat_id, group_id, current_user.id) do
      {:ok, _group} ->
        updated_chats = Chats.list_user_chats(current_user.id, options: %{"group_id" => group_id})
        formatted_chats = Enum.map(updated_chats, &Serializer.chat_serialize/1)
        new_state = socket.assigns.state

                    |> Map.put("chats_list", formatted_chats )

        # Шлем обновленный монолит-стейт во фронтенд
        push(socket, "sync", new_state)

        # Сохраняем обновленное состояние в процессе сокета
        {:reply, :ok, assign(socket, :state, new_state)}
      {:error, _changeset} ->
        {:reply, {:error, %{reason: "failed_to_add_chat"}}, socket}
    end
  end

  @doc"""
  UPDATE_CHAT_GROUP:              Функция обновляет группу, удаляя от туда чат :REMOVE
  """
  def handle_in("click_update_chat_group", %{"chat_id" => chat_id, "group_id" => group_id, "action" => "remove"}, socket) do
    current_user = socket.assigns.current_user

    options = case group_id do
      nil -> %{}
      id  -> %{"group_id" => id}
    end

    case Chats.remove_chat_from_group(chat_id, current_user.id) do
      {:ok, _group} ->
        updated_chats = Chats.list_user_chats(current_user.id, options: options)
        formatted_chats = Enum.map(updated_chats, &Serializer.chat_serialize/1)
        new_state = socket.assigns.state

                    |> Map.put("chats_list", formatted_chats )

        # Шлем обновленный монолит-стейт во фронтенд
        push(socket, "sync", new_state)

        # Сохраняем обновленное состояние в процессе сокета
        {:reply, :ok, assign(socket, :state, new_state)}
      {:error, _changeset} ->
        {:reply, {:error, %{reason: "failed_to_remove_chat_from_group"}}, socket}
    end
  end

  @doc"""
  REMOVE GROUP:               Функция удаляет группу :REMOVE GROUP
  """
  def handle_in("click_remove_group", %{"group_id" => group_id, "action" => "remove"}, socket) do
    current_user = socket.assigns.current_user

    case Chats.remove_group(group_id, current_user.id) do
      {:ok, _group} ->
        updated_groups = Chats.list_user_groups(current_user.id)
        formatted_groups = Enum.map(updated_groups, &Serializer.group_serialize/1)
        new_state = socket.assigns.state

                    |> Map.put("groups", formatted_groups )
                    |> Map.put("deleted_group_id", group_id)

        # Шлем обновленный монолит-стейт во фронтенд
        push(socket, "sync", new_state)

        # Сохраняем обновленное состояние в процессе сокета
        {:reply, :ok, assign(socket, :state, new_state)}
      {:error, _changeset} ->
        {:reply, {:error, %{reason: "failed_to_remove_group"}}, socket}
    end
  end

  #==============================
  #------UPDATE CHAT ACTIONS-----
  #==============================
  defp execute_action(user_id, %PayloadParams{action: "update_title", chat_id: chat_id, title: title}) do
    Chats.update_chat(chat_id, user_id, %{"title" => title})
  end

  defp execute_action(user_id, %PayloadParams{action: "toggle_pin", chat_id: chat_id, group_id: group_id}) do
    Chats.update_chat_toggle(user_id, chat_id, group_id)
  end

  defp execute_action(user_id, %PayloadParams{action: "delete", chat_id: chat_id}) do
    Chats.remove_chat(chat_id, user_id)
  end

  defp execute_action(_user_id, _data) do
    {:error, :unknown_action}
  end
end