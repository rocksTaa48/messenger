defmodule Messenger.Accounts do

  import Ecto.Query, warn: false
  alias Messenger.Repo
  alias Messenger.Accounts.{User, Transaction, Balance, Payment, Ledger}
  alias Messenger.AiProfiles
  alias Messenger.Chats
  alias Messenger.Chats.{Message, Chat, ChatImage}
  alias Ecto.Multi
  alias Messenger.CreditConverter

  # Функция получения юзера по ID так-же получаем по current_user
  def get_user(id), do: Repo.get(User, id)

  @doc """
  Основная функция Silent Login. Принимает сырую строку initData. Комбайн входа,
  проверяет подпись, парсит данные, регистрирует или логинит пользователя.
  """
  def silent_login(init_data) do
    # Читаем токен из конфига
    bot_token = Application.get_env(:messenger, :telegram)[:bot_token]

    case verify_telegram_data(init_data, bot_token) do
      {:ok, tg_user_map} ->
        # Телеграм возвращает id как число.
        telegram_id = tg_user_map["id"]
        # Собираем все пришедшие параметры для создания/обновления
        attrs = %{
          telegram_id: telegram_id,
          username: tg_user_map["username"],
          first_name: tg_user_map["first_name"],
          last_name: tg_user_map["last_name"],
          # Сохраняем весь сырой map, полученный от Telegram
          raw_data: tg_user_map
        }

        case find_and_sync_user(telegram_id, attrs) do
          # Логиним и обновляем данные если есть что обновить
          {:ok, %User{} = user} ->
            {:ok, :logged_in, user}
          # Логиним нового пользователя
          {:ok, %{user: new_user}} ->
            {:ok, :registered_pending, new_user}
          # Падаем
          {:error, %Ecto.Changeset{} = changesets} ->
            {:error, changesets}
          # Падаем
          {:error, _op, %Ecto.Changeset{} = changesets, _changes} ->
            {:error, changesets}
        end

      {:error, :invalid_signature} ->
        {:error, :unauthorized}
    end
  end

  defp find_and_sync_user(telegram_id, attrs) do
    case Repo.get_by(User, telegram_id: telegram_id) do
      %User{} = user ->
        user
        |> User.changeset(attrs)
        |> Repo.update()

      nil ->
        # Если пользователя нет. При первой регистрации жестко задаем роль "pending"
        ai_model = Messenger.AiProfiles.get_default_user_ai_model("free", "llm")
        registration_attrs = Map.merge(attrs, %{role: "pending", status: "free", ai_model_id: ai_model.id})
        Multi.new()
        |> Multi.insert(:user, User.changeset(%User{}, registration_attrs))
        |> Multi.insert(:balance, fn %{user: user} -> Balance.changeset(%Balance{}, %{
          user_id: user.id,
          available_credits: "25",
          status: user.status
        }) end)
        |> Repo.transaction()
    end
  end

  @doc """
  Криптографическая проверка подписи Telegram.
  Алгоритм строго по документации Telegram Mini Apps.
  """
  def verify_telegram_data(init_data, bot_token) do
    # Парсим URL-query строку в мапу (key-value)
    params = URI.decode_query(init_data)

    # Вытаскиваем хэш, который прислал телеграм для проверки
    provided_hash = Map.get(params, "hash")

    # Готовим строку, сортируем ключи по алфавиту, исключая hash)
    data_check_string =
      params

      |> Map.drop(["hash"])
      |> Enum.sort()
      |> Enum.map(fn {k, v} -> "#{k}=#{v}" end)

      |> Enum.join("\n")

    # HMAC-SHA256 от константы WebAppData с ключом bot_token !!! Потом переделать на отдельную функцию!!!
    secret_key = :crypto.mac(:hmac, :sha256, "WebAppData", bot_token)

    # HMAC-SHA256 от нашей data_check_string с полученным secret_key
    calculated_hash =
      :crypto.mac(:hmac, :sha256, secret_key, data_check_string)
      |> Base.encode16(case: :lower) # Переводим в нижний регистр hex-строки

    # Сравниваем хэши. Если совпали — парсим поле user
    if calculated_hash == provided_hash do
      # Внутри initData поле user лежит как JSON-строка
      case Jason.decode(Map.get(params, "user", "{}")) do
        {:ok, user_map} -> {:ok, user_map}
        {:error, _} -> {:error, :invalid_signature}
      end
    else
      {:error, :invalid_signature}
    end
  end

  @doc"""
  Секция для работы с транзакциями
  """
  def record_transaction(attrs) do
    %Transaction{}
    |> Transaction.changeset(attrs)
    |> Repo.insert!()
  end

  @doc"""
  Получение USAGE пользователя по моделям, для отображения в окне статистики
  """
  def get_user_usage_ai_models(user_id, period \\ "all") do
    Transaction
    |> where([t], t.user_id == ^user_id)
    |> filter_by_period(period) # фильтр даты
    |> group_by([t], t.ai_model_id)
    |> order_by([t], desc: sum(t.tokens_total))
    |> select([t], %{
      ai_model_id: t.ai_model_id,
      cost: sum(t.cost_total),
      tokens: sum(t.tokens_total)
    })
    |> Repo.all()
    |> Enum.map(fn row ->
    %{
      ai_model_id: row.ai_model_id,
      credits: CreditConverter.to_api(CreditConverter.usd_to_credits(row.cost)),
      tokens: row.tokens || 0,
      cost_usd: Decimal.to_string(row.cost)
    }
    end)
  end

  # Если выбран фильтр "Все время" то дату не фильтруем
  defp filter_by_period(query, "all"), do: query

  # В остальных случаях высчитываем смещение назад от текущего момента
  defp filter_by_period(query, period) do
    now = DateTime.utc_now()

    start_date =
      case period do
        "1_hour"  -> DateTime.shift(now, hour: -1)
        "1_day"   -> DateTime.shift(now, day: -1)
        "7_days"  -> DateTime.shift(now, day: -7)
        "1_month" -> DateTime.shift(now, month: -1)
        _         -> now # на случай неверного аргумента
      end

    where(query, [t], t.inserted_at >= ^start_date)
  end

  @doc"""
  Обновление профиля пользователя
  """
  def update_user_profile(user_id, attrs) do
    case Repo.get(User, user_id) do
      nil ->
        {:error, :not_found}

      user ->
        user
        |> User.changeset(attrs)
        |> Repo.update()
    end
  end

  @doc"""
  Создание инвойса
  """
  def create_invoice(attrs) do
    %Payment{}
    |> Payment.changeset(attrs)
    |> Repo.insert()
  end

  def payment_update(%Payment{} = payment, attrs) do
    payment
    |> Payment.changeset(attrs)
    |> Repo.update()
  end

  def get_user_balance(user_id) do
    Balance
    |> where(user_id: ^user_id)
    |> Repo.one()
  end

  @doc"""
  Получаем Payment
  """
  def get_payment(payment_id) do
    case Repo.get(Payment, payment_id) do
      nil ->
        {:error, :not_found}
      payment ->
        payment
    end
  end

  def get_payment_via_order_id(order_id) do
    case Repo.get_by(Payment, external_order_id: order_id) do
      nil ->
        {:error, :not_found}
      payment ->
        payment
    end
  end

  def get_stuck_ton_payments do
    statuses = ["pending", "processing", "expired"]
    Payment
    |> where([p], p.status in ^statuses)
    |> where([p], p.provider == "ton_connect")
    |> where([p], p.inserted_at > ago(24, "hour"))
    |> Repo.all()
  end

  @doc """
  Ебейшая атомарная функция, создается при ответе от модели, сразу выполняя весь процесс от записи
  сообщения до биллинга транзакции
  """
  # ══════════════════════════════════════════════════════════════
  # КЛАУЗА: WHISPER
  # ══════════════════════════════════════════════════════════════
  def finalize_transaction!(user_id, chat_id, %{type: :whisper} = attrs, real_cost) do
    real_cost = to_decimal(real_cost)
    credits_cost = CreditConverter.usd_to_credits(real_cost)

    case Repo.get_by(Transaction, generation_id: attrs.generation_id) do
      nil ->
        Multi.new()
        |> Multi.insert(:transaction, Transaction.changeset(%Transaction{}, %{
          user_id: user_id,
          ai_model_id: attrs.ai_model_id,
          generation_id: attrs.generation_id,
          tokens_prompt: 0,
          tokens_completion: 0,
          tokens_total: 0,
          cost_prompt: Decimal.new(0),
          cost_completion: Decimal.new(0),
          cost_total: real_cost,
          metadata: %{
            "action" => "chat_transcript_voice",
            "chat_id" => chat_id,
            "seconds" => attrs.seconds,
            "credits_cost" => credits_cost
          }
        }))
        |> Multi.insert(:ledger, fn %{transaction: tx} ->
          Ledger.changeset(%Ledger{}, %{
            user_id: user_id,
            type: "charge",
            amount_credits: credits_cost,
            description: "Whisper transcription (#{attrs.seconds}s)",
            metadata: %{
              "transaction_id" => tx.id,
              "generation_id" => attrs.generation_id,
              "chat_id" => chat_id,
              "real_cost" => real_cost
            }
          })
        end)
        |> Multi.run(:balance, fn repo, _changes ->
          query = from(b in Balance, where: b.user_id == ^user_id, lock: "FOR UPDATE")
          case repo.one(query) do
            nil -> {:error, :balance_not_found}
            balance ->
              balance
              |> Balance.changeset(%{available_credits: Decimal.sub(balance.available_credits, credits_cost)})
              |> repo.update()
          end
        end)
        |> Repo.transaction()
        |> case do
             {:ok, %{balance: %Balance{available_credits: new_balance}}} ->
               {new_balance, nil}

             {:error, _step, reason, _changes} ->
               raise "finalize_transaction!(whisper) failed: #{inspect(reason)}"
           end

      _existing ->
        balance =
          case get_user_balance(user_id) do
            %Balance{available_credits: c} when not is_nil(c) -> c
            _ -> Decimal.new(0)
          end
        {balance, nil}
    end
  end

  # ══════════════════════════════════════════════════════════════
  # КЛАУЗА: ORCHESTRATOR
  # ══════════════════════════════════════════════════════════════
  def finalize_transaction!(user_id, chat_id, %{type: :orchestrator} = attrs, real_cost) do
    real_cost = to_decimal(real_cost)
    credits_cost = CreditConverter.usd_to_credits(real_cost)
    usage = attrs.usage || %{}
    chat = Chats.get_chat(user_id, chat_id)

    case Repo.get_by(Transaction, generation_id: attrs.generation_id) do
      nil ->
        Multi.new()
        |> Multi.insert(:message, Message.changeset(%Message{}, %{
          user_id: user_id,
          chat_id: chat_id,
          ai_model_id: attrs.ai_model_id,
          request_id: attrs.request_id,
          role: "assistant",
          content: attrs.content,
          is_aborted: false,
          metadata: attrs.metadata,
          tokens_prompt:     Map.get(usage, "prompt_tokens", 0),
          tokens_completion: Map.get(usage, "completion_tokens", 0),
          tokens_total:      Map.get(usage, "total_tokens", 0),
          cost_prompt:       Map.get(usage, "cost_prompt", Decimal.new(0)),
          cost_completion:   Map.get(usage, "cost_completion", Decimal.new(0)),
          cost_total:        real_cost
        }))
        |> Multi.update(:chat, Chat.changeset_for_update_last_message_or_model(chat, %{
          "last_message" => String.slice(attrs.content, 0, 50),
          "ai_model_id" => attrs.ai_model_id
        }))
        |> Multi.insert(:transaction, fn %{message: message} ->
          Transaction.changeset(%Transaction{}, %{
            user_id: user_id,
            ai_model_id: attrs.ai_model_id,
            generation_id: attrs.generation_id,
            tokens_prompt:     Map.get(usage, "prompt_tokens", 0),
            tokens_completion: Map.get(usage, "completion_tokens", 0),
            tokens_total:      Map.get(usage, "total_tokens", 0),
            cost_prompt:       Map.get(usage, "cost_prompt", Decimal.new(0)),
            cost_completion:   Map.get(usage, "cost_completion", Decimal.new(0)),
            cost_total:        real_cost,
            metadata: %{
              "action" => "orchestrator",
              "request_id" => attrs.request_id,
              "chat_id" => chat_id,
              "message_id" => message.id,
              "credits_cost" => credits_cost
            }
          })
        end)
        |> Multi.insert(:ledger, fn %{transaction: tx} ->
          Ledger.changeset(%Ledger{}, %{
            user_id: user_id,
            type: "charge",
            amount_credits: credits_cost,
            description: "Orchestrator prompt generation",
            metadata: %{
              "transaction_id" => tx.id,
              "generation_id" => attrs.generation_id,
              "request_id" => attrs.request_id,
              "chat_id" => chat_id,
              "real_cost" => real_cost
            }
          })
        end)
        |> Multi.run(:balance, fn repo, _changes ->
          case repo.one(from b in Balance, where: b.user_id == ^user_id, lock: "FOR UPDATE") do
            nil -> {:error, :balance_not_found}
            balance ->
              balance
              |> Balance.changeset(%{available_credits: Decimal.sub(balance.available_credits, credits_cost)})
              |> repo.update()
          end
        end)
        |> Repo.transaction()
        |> case do
             {:ok, %{balance: %Balance{available_credits: b}, message: %Message{id: mid}}} -> {b, mid}
             {:error, _step, reason, _changes} -> raise "finalize_transaction!(orchestrator) failed: #{inspect(reason)}"
           end

      existing ->
        balance =
          case get_user_balance(user_id) do
            %Balance{available_credits: c} when not is_nil(c) -> c
            _ -> Decimal.new(0)
          end
        {balance, get_in(existing.metadata || %{}, ["message_id"])}
    end
  end

  # ══════════════════════════════════════════════════════════════
  # КЛАУЗА: IMAGE_SESSION
  # ══════════════════════════════════════════════════════════════
  def finalize_transaction!(user_id, chat_id, %{type: :image} = attrs, real_cost) do
    real_cost = to_decimal(real_cost)
    credits_cost = CreditConverter.usd_to_credits(real_cost)

    case Repo.get_by(Transaction, generation_id: attrs.generation_id) do
      nil ->
        Multi.new()
        |> Multi.insert(:chat_image,
             ChatImage.changeset(%ChatImage{}, Map.put(
               attrs.image_attrs, "message_id",
               attrs.message_id))
           )
        |> Multi.insert(:transaction, fn %{chat_image: ci} ->
          Transaction.changeset(%Transaction{}, %{
            user_id: user_id,
            ai_model_id: attrs.ai_model_id,
            generation_id: attrs.generation_id,
            tokens_prompt: 0,
            tokens_completion: 0,
            tokens_total: 0,
            cost_prompt: Decimal.new(0),
            cost_completion: Decimal.new(0),
            cost_total: real_cost,
            metadata: %{
              "action" => "chat_image_generation",
              "chat_id" => chat_id,
              "chat_image_id" => ci.id,
              "message_id" => attrs.message_id,
              "credits_cost" => credits_cost
            }
          })
        end)
        |> Multi.insert(:ledger, fn %{transaction: tx} ->
          Ledger.changeset(%Ledger{}, %{
            user_id: user_id,
            type: "charge",
            amount_credits: credits_cost,
            description: "Image generation",
            metadata: %{
              "transaction_id" => tx.id,
              "generation_id" => attrs.generation_id,
              "chat_id" => chat_id,
              "real_cost" => real_cost
            }
          })
        end)
        |> Multi.run(:message, fn repo, _changes ->
          case repo.get(Message, attrs.message_id) do
            nil ->
              {:error, :not_found}
            message ->
              new_metadata = Map.put(
                message.metadata,
                "generated_image_id",
                Path.rootname(attrs.image_attrs["thumb_storage_key"])
              )
              Message.changeset(message, %{metadata: new_metadata})
              |> repo.update()
          end
        end)
        |> Multi.run(:balance, fn repo, _changes ->
          case repo.one(from b in Balance, where: b.user_id == ^user_id, lock: "FOR UPDATE") do
            nil -> {:error, :balance_not_found}
            balance ->
              balance
              |> Balance.changeset(%{available_credits: Decimal.sub(balance.available_credits, credits_cost)})
              |> repo.update()
          end
        end)
        |> Repo.transaction()
        |> case do
             {:ok, %{balance: %Balance{available_credits: b}, chat_image: %ChatImage{id: ci_id}}} -> {b, ci_id}
             {:error, _step, reason, _changes} -> raise "finalize_transaction!(image) failed: #{inspect(reason)}"
           end

      existing ->
        balance =
          case get_user_balance(user_id) do
            %Balance{available_credits: c} when not is_nil(c) -> c
            _ -> Decimal.new(0)
          end
        {balance, get_in(existing.metadata || %{}, ["chat_image_id"])}
    end
  end

  # ══════════════════════════════════════════════════════════════
  # КЛАУЗА: FALLBACK TEXT2TEXT STREAMING
  # ══════════════════════════════════════════════════════════════
  def finalize_transaction!(user_id, chat_id, attrs, real_cost) do
    real_cost = to_decimal(real_cost)
    credits_cost = CreditConverter.usd_to_credits(real_cost)
    usage = attrs.usage || %{}
    chat = Chats.get_chat(user_id, chat_id)

    case Repo.get_by(Transaction, generation_id: attrs.generation_id) do
      nil ->
        Multi.new()
        |> Multi.insert(:message, Message.changeset(%Message{}, %{
          user_id: user_id,
          chat_id: chat_id,
          ai_model_id: attrs.ai_model_id,
          request_id: attrs.request_id,
          role: "assistant",
          content: attrs.content,
          is_aborted: attrs.is_aborted,
          status: attrs.status,
          tokens_prompt:     Map.get(usage, "prompt_tokens", 0),
          tokens_completion: Map.get(usage, "completion_tokens", 0),
          tokens_total:      Map.get(usage, "total_tokens", 0),
          cost_prompt:       Map.get(usage, "cost_prompt", Decimal.new(0)),
          cost_completion:   Map.get(usage, "cost_completion", Decimal.new(0)),
          cost_total:        real_cost
        }))
        |> Multi.update(:chat, Chat.changeset_for_update_last_message_or_model(chat, %{
          "last_message" => String.slice(attrs.content, 0, 50),
          "ai_model_id" => attrs.ai_model_id
        }))
        |> Multi.insert(:transaction, fn %{message: message} ->
          Transaction.changeset(%Transaction{}, %{
            user_id: user_id,
            ai_model_id: attrs.ai_model_id,
            generation_id: attrs.generation_id,
            tokens_prompt:     Map.get(usage, "prompt_tokens", 0),
            tokens_completion: Map.get(usage, "completion_tokens", 0),
            tokens_total:      Map.get(usage, "total_tokens", 0),
            cost_prompt:       Map.get(usage, "cost_prompt", Decimal.new(0)),
            cost_completion:   Map.get(usage, "cost_completion", Decimal.new(0)),
            cost_total:        real_cost,
            metadata: %{
              "request_id" => attrs.request_id,
              "chat_id" => chat_id,
              "message_id" => message.id,
              "is_aborted" => attrs.is_aborted,
              "credits_cost" => credits_cost
            }
          })
        end)
        |> Multi.insert(:ledger, fn %{transaction: transaction} ->
          Ledger.changeset(%Ledger{}, %{
            user_id: user_id,
            type: "charge",
            amount_credits: credits_cost,
            description: "AI generation (#{if attrs.is_aborted, do: "aborted", else: "completed"})",
            metadata: %{
              "transaction_id" => transaction.id,
              "generation_id" => attrs.generation_id,
              "request_id" => attrs.request_id,
              "chat_id" => chat_id,
              "real_cost" => real_cost
            }
          })
        end)
        |> Multi.run(:balance, fn repo, _changes ->
          query = from(b in Balance, where: b.user_id == ^user_id, lock: "FOR UPDATE")

          case repo.one(query) do
            nil -> {:error, :balance_not_found}
            balance ->
              balance
              |> Balance.changeset(%{available_credits: Decimal.sub(balance.available_credits, credits_cost)})
              |> repo.update()
          end
        end)
        |> Repo.transaction()
        |> case do
             {:ok, %{
               balance: %Balance{available_credits: new_balance},
               message: %Message{id: message_id}
             }} ->
               {new_balance, message_id}

             {:error, _step, reason, _changes} ->
               raise "finalize_transaction failed: #{inspect(reason)}"
           end

      existing ->
        %Balance{available_credits: balance} = get_user_balance(user_id)
        message_id = get_in(existing.metadata || %{}, ["message_id"])
        {balance, message_id}
    end
  end

  # ══════════════════════════════════════════════════════════════
  # -------------- Зачисление баланса пользователю ---------------
  # ══════════════════════════════════════════════════════════════

  # ══════════════════════════════════════════════════════════════
  # ---------------------- Крипта TON Connect --------------------
  # ══════════════════════════════════════════════════════════════
  def crypto_payment_complete(payment, event, credits, received_usdt) do
    Multi.new()
    |> Multi.run(:locked, fn repo, _ ->
      case repo.one(from p in Payment, where: p.id == ^payment.id, lock: "FOR UPDATE") do
        %Payment{status: state} = fresh when state in ["pending", "processing", "expired"] ->
          {:ok, fresh}

        _ ->
          {:error, :already_done}
      end
    end)
    |> Multi.update(:payment, fn %{locked: fresh} ->
      Payment.changeset(fresh, %{
        status: "completed",
        amount_credits: credits,
        amount_original: received_usdt,
        tx_hash: event["event_id"]
      })
    end)
    |> Multi.insert(:ledger, fn %{locked: fresh} ->
      Ledger.changeset(%Ledger{}, %{
        user_id: fresh.user_id,
        payment_id: fresh.id,
        amount_credits: credits,
        type: "top_up",
        description: "Incoming payment",
        metadata: %{
          "tx_hash" => event["event_id"],
          "amount_original" => Decimal.to_string(received_usdt),
          "network" => fresh.metadata["network"]
        }
      })
    end)
    |> Multi.run(:credit, fn repo, %{locked: fresh} ->
      add_credits(repo, fresh.user_id, credits)
    end)
    |> Multi.run(:user, fn repo, %{locked: fresh} ->
      up_to_premium_user_status(repo, fresh.user_id)
    end)
    |> Repo.transaction()
  end

  # ══════════════════════════════════════════════════════════════
  # ----------------------- Telegram Stars -----------------------
  # ══════════════════════════════════════════════════════════════
  def complete_stars_payment(payment, %{charge_id: charge_id, credits: credits, stars: stars, usd: usd}) do
    Multi.new()
    |> Multi.run(:locked, fn repo, _ ->
      case repo.one(from p in Payment, where: p.id == ^payment.id, lock: "FOR UPDATE") do
        %Payment{status: s} = fresh when s in ["pending", "expired"] ->
          {:ok, fresh}
        _ ->
          {:error, :already_done}
      end
    end)
    |> Multi.update(:payment, fn %{locked: fresh} ->
      Payment.changeset(fresh, %{
        status: "completed",
        amount_credits: credits,
        tx_hash: charge_id,
        metadata: Map.merge(fresh.metadata || %{}, %{
          "stars" => stars,
          "usd" => usd
        })
      })
    end)
    |> Multi.insert(:ledger, fn %{locked: fresh} ->
      Ledger.changeset(%Ledger{}, %{
        user_id: fresh.user_id,
        payment_id: fresh.id,
        amount_credits: credits,
        type: "top_up",
        description: "Stars payment",
        metadata: %{
          "tx_hash" => charge_id,
          "stars" => stars,
          "usd" => usd,
          "network" => "XTR"
        }
      })
    end)
    |> Multi.run(:credit, fn repo, %{locked: fresh} ->
      add_credits(repo, fresh.user_id, credits)
    end)
    |> Multi.run(:user, fn repo, %{locked: fresh} ->
      up_to_premium_user_status(repo, fresh.user_id)
    end)
    |> Repo.transaction()
  end

  defp add_credits(repo, user_id, %Decimal{} = amount_credits) do
    query =
      from(b in Balance,
        where: b.user_id == ^user_id,
        select: b.available_credits
      )

    case repo.update_all(query, inc: [available_credits: amount_credits]) do
      {1, [new_balance]} ->
        {:ok, new_balance}

      {0, _} ->
        {:error, :balance_not_found}
    end
  end

  defp up_to_premium_user_status(repo, user_id) do
    query =
      from(u in User,
        where: u.id == ^user_id and u.status == "free",
        select: u.status
      )

    case repo.update_all(query, set: [status: "premium"]) do
      {1, [new_status]} ->
        {:ok, new_status}

      {0, _} ->
        # Юзер уже "premium", идем дальше
        {:ok, :already_premium}
    end
  end

  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(v) when is_integer(v) or is_binary(v), do: Decimal.new(v)
  defp to_decimal(v) when is_float(v), do: Decimal.from_float(v)
end
