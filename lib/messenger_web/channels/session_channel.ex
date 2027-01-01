defmodule MessengerWeb.SessionChannel do
  # Этот модуль является каналом
  use MessengerWeb, :channel
  alias Messenger.Accounts
  alias Messenger.Chats
  alias Messenger.AiProfiles
  alias Messenger.Serializer
  alias MessengerWeb.Actions.{BaseActions, ChatActions, UserActions}

  @doc """
  Это главный джоин, реализацию я определил в один канал, тоетсь в гостинную 'session:lobby' здесь и будут происходить
  все изменения, движение данных, один канал на все, со временем я реализую 'DELTA' изменения, что бы не отдавать
  каждый раз ПОЛНЫЙ стейт. Это компромиссное решение в виду моей не охоты управлять лапшой из каналов,
  которая потом обязательно будет ':chats, :messages, :settings etc' и потом можно будет утонуть в сторах
  на фронте, а так как я не силен во фронтенде, мне этой лишней работы не нужно.
  """
  @impl true
  def join("session:lobby", payload, socket) do
    current_user = socket.assigns.current_user
    # Извлекаем навигационный контекст, присланный фронтендом
    # Если это самый первый вход (или пустой payload), дефолтимся на "chats", если же нет ---->

    nav_context = Map.get(payload, "nav_context", %{"screen" => "chats"})
    screen = Map.get(nav_context, "screen", "chats")
    params = Map.get(nav_context, "params", %{})

    # Базовые данные, нужные всегда, такие как - профиль, группы, список профилей ИИ, может еще чего.
    groups = Chats.list_user_groups(current_user.id)

    formatted_groups = Enum.map(groups, &Serializer.group_serialize/1)

    # Подписываемся на изменения обязательно!
    Phoenix.PubSub.subscribe(Messenger.PubSub, "user:#{current_user.id}:lobby")

    user_avatar = current_user.raw_data["photo_url"]
    user_first_name = current_user.raw_data["first_name"]
    user_last_name = current_user.raw_data["last_name"]
    balance = Accounts.get_user_balance(current_user.id)
    # Общая структура стейта передаваемого на фронт
    base_state = %{
      "user" => %{
        "id" => current_user.id,
        "telegram_id" => current_user.telegram_id,
        "username" => current_user.username,
        "role" => current_user.role,
        "photo_url" => user_avatar,
        "first_name" => user_first_name,
        "last_name" => user_last_name,
        "status" => current_user.status,
        "ai_model_id" => current_user.ai_model_id,
        "image_ai_model_id" => current_user.image_ai_model_id,
        "profile_overrides" => current_user.profile_overrides,
        "credits" => Decimal.to_string(balance.available_credits)
      },
      "groups" => formatted_groups,
      "settings" => %{"theme" => "dark", "lang" => "ru"} # если нужно
    }

    # Здесь наполняем стейт !динамически! в зависимости от экрана восстановления
    initial_tree_state = build_state_for_screen(screen, params, base_state, current_user.id)

    authorized_socket = assign(socket, :state, initial_tree_state)
    {:ok, initial_tree_state, authorized_socket}
  end

  # --- Хелперы для сборки стейта под конкретный экран ---

  # Если: Юзер был на экране списков чатов
  defp build_state_for_screen("chats", params, base_state, user_id) do
    group_id = Map.get(params, "group_id")

    options = case group_id do
      "All" -> %{}
      nil   -> %{}
      id    -> %{"group_id" => id}
    end

    chats = Chats.list_user_chats(user_id, options: options)
    formatted_chats = Enum.map(chats, &Serializer.chat_serialize/1)
    ai_models = AiProfiles.get_all_users_ai_models
    formatted_models = Enum.map(ai_models, &Serializer.ai_model_serialize/1)

    base_state
    |> Map.put("chats_list", formatted_chats)
    |> Map.put("ai_models", formatted_models)
    |> Map.put("has_more_chats", length(formatted_chats) >= 15)
    |> Map.put("active_chat", nil)
  end

  # Если: Юзер был внутри конкретного чата, мы восстанавливаем его
  defp build_state_for_screen("inside_chat", params, base_state, user_id) do
    chat_id = Map.get(params, "chat_id")
    group_id = Map.get(params, "group_id")
    chat = Chats.get_chat(user_id, chat_id)

    serialized_image_session = if chat.is_image_session do
      Serializer.image_session_serialize(chat.image_session)
    else
      %{}
    end

    # Загружаем сообщения активного чата
    active_chat_messages = case Chats.get_chat_messages(chat_id, user_id) do
      nil -> nil
      messages -> Enum.map(messages, &Serializer.message_serialize(&1, chat)) # Сериализация сообщений активного чата
    end

    base_state
    |> Map.put("active_chat", %{
      "id" => chat_id,
      "group_id" => chat.group_id,
      "ai_model_id" => to_string(chat.ai_model_id),
      "messages" => active_chat_messages,
      "profile_overrides" => chat.profile_overrides,
      "is_image_session" => chat.is_image_session || false,
      "has_more_messages" => length(active_chat_messages) >= 15
    })
    |> Map.put("image_session", serialized_image_session)
  end

  # Если: Юзер был внутри конкретного чата, мы восстанавливаем его
  defp build_state_for_screen("new_chat", params, base_state, user_id) do
  end

  # Если: Юзер был в настройках
  defp build_state_for_screen("settings", _params, base_state, user_id) do
    user_hour_usage = Messenger.Accounts.get_user_usage_ai_models(user_id, "1_hour")

    chats = Chats.list_user_chats(user_id)
    formatted_chats = Enum.map(chats, &Serializer.chat_serialize/1)

    base_state
    |> Map.put("chats_list", formatted_chats)
    |> Map.put("has_more_chats", length(formatted_chats) >= 15)
    |> Map.put("active_chat", nil)
    # Тут нужно будет дополнить специфичными данными настроек, когда дело дойдет!!!
  end

  # Фоллбек на случай непредвиденного экрана
  defp build_state_for_screen(_, _params, base_state, user_id), do: build_state_for_screen("chats", %{}, base_state, user_id)

  # Все общие экшены перенаправляем в BaseActions
  def handle_in("base:" <> event, payload, socket) do
    BaseActions.handle_in(event, payload, socket)
  end

  # Все экшены чата перенаправляем в ChatActions
  def handle_in("chat:" <> event, payload, socket) do
    ChatActions.handle_in(event, payload, socket)
  end

  # Все экшены пользователя перенаправляем в UserActions
  def handle_in("user:" <> event, payload, socket) do
    UserActions.handle_in(event, payload, socket)
  end


  @doc """
  Это участок принятия сообщений!!!
  """

  # 1. Пушим событие на фронтенд.
  @impl true
  def handle_info({:ai_token, %{chat_id: chat_id, token: token, ai_model_id: ai_model_id} = payload}, socket) do
    # Отправляем токен на фронтенд
    push(socket, "ai:token", payload)
    {:noreply, socket}
  end

  # 2. Ошибка при генерации AI
  @impl true
  def handle_info({:ai_stream_error, %{chat_id: chat_id, reason: reason} = payload}, socket) do
    push(socket, "ai:stream_error", payload)
    {:noreply, socket}
  end

  # 3. Стрим завершен команда done
  @impl true
  def handle_info({:ai_stream_done, payload}, socket) do
    push(socket, "ai:stream_done", payload)
    {:noreply, socket}
  end

  # 4. Оркестратор вернул JSON с prompt.
  @impl true
  def handle_info({:ai_orchestrator_done, payload}, socket) do
    push(socket, "ai:orchestrator_done", payload)
    {:noreply, socket}
  end

  # 5. Оркестратор вернул Шнягу.
  @impl true
  def handle_info({:ai_orchestrator_error, payload}, socket) do
    push(socket, "ai:orchestrator_error", payload)
    {:noreply, socket}
  end

  # 6. Картинка успешно сгенерирована и сохранена.
  @impl true
  def handle_info({:ai_image_done, payload}, socket) do
    push(socket, "ai:image_done", payload)
    {:noreply, socket}
  end

  # 7. Генерация картинки упала — показываем ошибку у того же assistant.
  @impl true
  def handle_info({:ai_image_error, payload}, socket) do
    push(socket, "ai:image_error", payload)
    {:noreply, socket}
  end

  # 8. Пушим событие на фронтенд обновили название чата.
  @impl true
  def handle_info({:chat_title_update, %{chat_id: chat_id, title: title}}, socket) do
    push(socket, "chat_title_update", %{
      chat_id: to_string(chat_id),
      title: title
    })
    {:noreply, socket}
  end

  # 9. Пушим событие на фронтенд ошибка название чата.
  @impl true
  def handle_info({:chat_title_error, %{chat_id: chat_id, reason: reason}}, socket) do
    push(socket, "chat_title_error", %{
      chat_id: to_string(chat_id),
      reason: reason
    })
    {:noreply, socket}
  end

  # 10. Пушим расшифровку голосового сообщения.
  def handle_info({:ai_transcript_done, payload}, socket) do
    push(socket, "ai:transcript_done", payload)
    {:noreply, socket}
  end

  # 11. Ошибка расшифровки голосового.
  def handle_info({:ai_transcript_error, payload}, socket) do
    push(socket, "ai:transcript_error", payload)
    {:noreply, socket}
  end

  # 12. Инвойс на оплату успешно создан
  @impl true
  def handle_info({:payment_invoice_created, payload}, socket) do
    push(socket, "payment:invoice_created", payload)
    {:noreply, socket}
  end

  # 13. Ошибка оплаты
  @impl true
  def handle_info({:payment_error, payload}, socket) do
    push(socket, "payment:error", payload)
    {:noreply, socket}
  end

  # 14. Оплата успешно произведена
  @impl true
  def handle_info({:payment_completed, payload}, socket) do
    push(socket, "payment:completed", payload)
    {:noreply, socket}
  end

  # 0. Фолбэк от неожиданного сообщения
  @impl true
  def handle_info(msg, socket) do
    # Можно оставить просто IO.inspect для отладки, или вообще убрать, если не нужно.
    IO.inspect(msg, label: "⚠️ Неожиданное сообщение в SessionChannel (PubSub)")
    {:noreply, socket}
  end
end
