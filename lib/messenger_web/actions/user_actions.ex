defmodule MessengerWeb.Actions.UserActions do
  import Phoenix.Channel, only: [push: 3]
  import Phoenix.Socket, only: [assign: 3]
  alias Messenger.{Accounts, Chats, AiProfiles, Serializer, CreditConverter}
  alias Messenger.Chats.PayloadParams
  require Logger

  @doc"""
  Эндпоинт для получения USAGE пользователя, отдаем конкретные данные за период на фронт
  """
  def handle_in("click_show_user_usage", payload, socket) do
    current_user = socket.assigns.current_user
    period = Map.get(payload, "period")
    case Accounts.get_user_usage_ai_models(current_user.id, period) do
      user_usage ->
        # Стейт не обновляем а только отдаем необходимое!
        {:reply, {:ok, %{
          "user_usage" => user_usage
        }},
          socket}
      {:error, reason} ->
        {:reply, {:error, %{reason: "failed_to_process_message"}}, socket}
    end
  end

  def handle_in("click_save_user_overrides", payload, socket) do
    current_user = socket.assigns.current_user
    with {:ok, data} <- PayloadParams.build(payload),
         {:ok, user} <-
           Accounts.update_user_profile(current_user.id, %{
             ai_model_id: data.ai_model_id,
             image_ai_model_id: data.image_ai_model_id,
             profile_overrides: data.profile_overrides
           }) do
      new_state = %{
        "user" => %{
          "ai_model_id" => to_string(user.ai_model_id),
          "image_ai_model_id" => to_string(user.image_ai_model_id),
          "profile_overrides" => user.profile_overrides || %{}
        }
      }

      push(socket, "sync", new_state)

      {:reply, :ok,
        socket
        |> assign(:current_user, user)
        |> assign(:state, new_state)}
    else
      {:error, %Ecto.Changeset{}} ->
        {:reply, {:error, %{reason: "validation_failed"}}, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: to_string(reason)}}, socket}
    end
  end

  def handle_in("show_user_balance", payload, socket) do
    current_user = socket.assigns.current_user
    case Accounts.get_user_balance(current_user.id) do
      user_balance ->
        # Стейт не обновляем а только отдаем необходимое!
        {:reply, {:ok, %{
          "user" => %{
            "credits" => Decimal.to_string(user_balance.available_credits)
          }
        }}, socket}
      {:error, reason} ->
        {:reply, {:error, %{reason: "failed_to_process_message"}}, socket}
    end
  end


  @doc"""
  Вызов инвойса у ClusterPay для оплаты криптой !!!Считать пока неактивной!!!
  """
  def handle_in("click_create_invoice", %{"amount" => amount, "network" => network}, socket) do
    current_user = socket.assigns.current_user
    custom_id = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
    case Accounts.create_clusterpay_invoice(%{
      user_id: current_user.id,
      provider: "clusterpay",
      amount_original: amount,
      currency_original: "USDT",
      amount_credits: CreditConverter.usd_to_credits_raw(amount),
      status: "pending",
      external_order_id: custom_id,
      metadata: %{
      "network" => network
      }
    }) do
      {:ok, payment} ->
        case push_to_clusterpay(payment) do
          {:ok, response_data} ->
            Phoenix.PubSub.broadcast(
              Messenger.PubSub,
              "user:#{current_user.id}:lobby",
              {:payment_invoice_created, %{
                payment_id: payment.id,
                payment_url: response_data.payment_url,
                exact_amount: to_string(response_data.exact_amount),
                address: response_data.address,
                network: network
              }}
            )

            {:reply, {:ok, response_data}, socket}

          {:error, _reason} ->
            {:reply, {:error, %{message: "Не удалось инициировать платеж в ClusterPay"}}, socket}
        end

      {:error, _changeset} ->
        {:reply, {:error, %{message: "Database ошибка создания инвойса"}}, socket}
    end
  end

  defp push_to_clusterpay(payment) do
    config = Application.get_env(:messenger, :clusterpay)
    network = payment.metadata["network"]
    wallet_address = config[:wallets][network]

    # Запрос к ClusterPay
    payload = %{
      amount: payment.amount_original,
      currency: payment.currency_original,
      callback_url: config[:callback_url],
      custom_id: payment.external_order_id,
      redirect_url: config[:redirect_url],
      wallets: %{to_string(network) => wallet_address}
    }

    Logger.warning("Payment for ClusterPay: #{inspect(payload)}")

    case Req.post("#{config[:base_url]}/api/v1/checkout",
           json: payload,
           headers: %{"Authorization" => "Bearer #{config[:api_key]}"}
         ) do
      {:ok, %{status: 200, body: body}} ->
        case Accounts.payment_update(payment, %{
          status: "processing",
          metadata: Map.merge(payment.metadata, %{
            "clusterpay_amount" => body["amount"],
            "payment_url" => body["payment_url"],
            "expires_at" => body["expires_at"]
          })
        }) do
          {:ok, updated_payment} ->
            {:ok, %{
              payment_id: updated_payment.id,
              payment_url: body["payment_url"],
              exact_amount: body["amount"],
              address: wallet_address
            }}

          {:error, changeset} ->
            Logger.error("Failed to Update Payment in DB: #{inspect(changeset)}")
            {:error, :db_update_failed}
        end

      {:ok, %{status: status, body: body}} ->
        Logger.error("ClusterPay API returned error status #{status}: #{inspect(body)}")
        {:error, :api_error}

      {:error, reason} ->
        Logger.error("Failed to connect ClusterPay: #{inspect(reason)}")
        {:error, :network_error}
    end
  end

  # =========================================================================
  # ---------------------- Создаем TON CONNECT инвойс -----------------------
  # =========================================================================

  def handle_in( "click_create_ton_invoice", %{"amount" => amount}, socket) do
    current_user = socket.assigns.current_user
    custom_id = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)

    case Accounts.create_invoice(%{
      user_id: current_user.id,
      provider: "ton_connect",
      amount_original: amount,
      currency_original: "USDT",
      amount_credits: CreditConverter.usd_to_credits_raw(amount),
      status: "pending",
      external_order_id: custom_id,
      metadata: %{
        "method" => "ton_connect",
        "network" => "TON"
      }
    }) do
      {:ok, payment} ->
        IO.inspect(payment, label: "TON Payment data for frontend")
        # возвращаем order_id фронту
        {:reply, {:ok, %{
          order_id: payment.external_order_id,
          payment_id: payment.id,
          amount: amount
        }}, socket}

      {:error, changeset} ->
        {:reply, {:error, %{message: "Database ошибка создания инвойса"}}, socket}
    end
  end

  # =========================================================================
  # -------------------- Создаем Telegram Stars инвойс ----------------------
  # =========================================================================

  def handle_in( "click_create_stars_invoice", %{"stars" => stars}, socket) do
    current_user = socket.assigns.current_user
    custom_id = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)

    # Переводм звезды в человекочитаемый формат фиатной валюты USD
    amount = CreditConverter.stars_to_usd(stars)

    case Accounts.create_invoice(%{
      user_id: current_user.id,
      provider: "telegram_stars",
      amount_original: stars,
      currency_original: "XTR",
      amount_credits: CreditConverter.usd_to_credits_raw(amount),
      status: "pending",
      external_order_id: custom_id,
      metadata: %{
        "method" => "telegram_stars",
        "network" => "XTR",
        "amount_with_usd" => amount
      }
    }) do
      {:ok, payment} ->
        case create_telegram_invoice(stars, custom_id) do
          {:ok, invoice_link} ->
            {:reply, {:ok, %{
              order_id: payment.external_order_id,
              payment_id: payment.id,
              invoice_link: invoice_link,
              stars: stars
            }}, socket}

          {:error, reason} ->
            {:reply, {:error, %{message: "Ошибка создания инвойса: #{reason}"}}, socket}
        end

      {:error, _changeset} ->
        {:reply, {:error, %{message: "Database ошибка создания инвойса"}}, socket}
    end
  end

  def handle_in("click_create_stars_invoice", params, socket) do
    with {:ok, %{stars: stars}} <- Accounts.PayloadParams.build(params) do
      current_user = socket.assigns.current_user
      custom_id = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)

      usd_amount = CreditConverter.stars_to_usd(stars)

      case Accounts.create_invoice(%{
        user_id: current_user.id,
        provider: "telegram_stars",
        amount_original: stars,
        currency_original: "XTR",
        amount_credits: CreditConverter.usd_to_credits_raw(usd_amount),
        status: "pending",
        external_order_id: custom_id,
        metadata: %{
          "method" => "telegram_stars",
          "network" => "XTR",
          "amount_usd" => usd_amount
        }
      }) do
        {:ok, payment} ->
          case create_telegram_invoice(stars, custom_id) do
            {:ok, invoice_link} ->
              {:reply, {:ok, %{
                order_id: payment.external_order_id,
                payment_id: payment.id,
                invoice_link: invoice_link,
                stars: stars
              }}, socket}

            {:error, reason} ->
              {:reply, {:error, %{message: "Ошибка создания инвойса: #{reason}"}}, socket}
          end

        {:error, _changeset} ->
          {:reply, {:error, %{message: "Database ошибка создания инвойса"}}, socket}
      end
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        message = Ecto.Changeset.traverse_errors(changeset, fn {msg, _opts} -> msg end)
                  |> Enum.map(fn {field, errors} -> "#{field}: #{Enum.join(errors, ", ")}" end)
                  |> Enum.join("; ")

        {:reply, {:error, %{message: message}}, socket}
    end
  end

  defp create_telegram_invoice(stars, payload) do
    bot_token = Application.get_env(:messenger, :telegram)[:bot_token]

    url = "https://api.telegram.org/bot#{bot_token}/createInvoiceLink"

    body = %{
      provider_token: "",
      currency: "XTR",
      title: "Пополнение баланса",
      description: "#{stars} звёзд",
      payload: payload,                # webhook
      prices: [%{label: "Пакет звёзд", amount: stars}]
    }

    case Req.post(url, json: body) do
      {:ok, %Req.Response{status: 200, body: %{"ok" => true, "result" => link}}} ->
        {:ok, link}

      {:ok, %Req.Response{status: _, body: %{"description" => error}}} ->
        {:error, error}

      {:error, reason} ->
        {:error, inspect(reason)}
    end
  end


end