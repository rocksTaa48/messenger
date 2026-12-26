defmodule MessengerWeb.TelegramWebhookController do
  use MessengerWeb, :controller

  alias Messenger.Accounts
  alias Messenger.CreditConverter

  def handle(conn, params) do
    IO.inspect(params, label: "WEBHOOK STARS PARAMS")
    case params do
      %{"pre_checkout_query" => query} ->
        handle_pre_checkout(query)

      %{"message" => %{"successful_payment" => payment}} ->
        handle_successful_payment(payment)

      _ ->
        :ignore
    end

    # Отдаем TG :200
    json(conn, %{ok: true})
  end

  # ==========================================================
  # -- pre_checkout_query: подтвердить или отклонить платёж --
  # ==========================================================
  defp handle_pre_checkout(%{"id" => query_id, "invoice_payload" => payload, "total_amount" => amount}) do
    case Accounts.get_payment_via_order_id(payload) do
      nil ->
        reject_checkout(query_id, "Инвойс не найден")
      payment ->
        # Проверяем что сумма совпадает
        if  Decimal.equal?(payment.amount_original, to_decimal(amount)) do
          confirm_checkout(query_id)
        else
          reject_checkout(query_id, "Сумма не совпадает")
        end
    end
  end

  defp confirm_checkout(query_id) do
    bot_token = Application.fetch_env!(:messenger, :telegram)[:bot_token]
    url = "https://api.telegram.org/bot#{bot_token}/answerPreCheckoutQuery"

    Req.post(url, json: %{
      pre_checkout_query_id: query_id,
      ok: true
    })
  end

  defp reject_checkout(query_id, reason) do
    bot_token = Application.fetch_env!(:messenger, :telegram)[:bot_token]
    url = "https://api.telegram.org/bot#{bot_token}/answerPreCheckoutQuery"

    Req.post(url, json: %{
      pre_checkout_query_id: query_id,
      ok: false,
      error_message: reason
    })
  end

  # ==========================================================
  # ------- successful_payment: начисляем кредиты ------------
  # ==========================================================
  defp handle_successful_payment(%{
    "invoice_payload" => payload,
    "telegram_payment_charge_id" => charge_id,
    "total_amount" => stars
  }) do
    case Accounts.get_payment_via_order_id(payload) do
      nil ->
        IO.warn("Stars payment not found for payload: #{payload}")
      payment ->
        if payment.status == "completed" do
          :ok
        else
          complete_stars_payment(payment, charge_id, stars)
        end
    end
  end

  defp complete_stars_payment(payment, charge_id, stars) do
    # Переводим звёзды → кредиты
    usd = CreditConverter.stars_to_usd(stars)
    credits = CreditConverter.usd_to_credits_raw(usd)

    result =
      Accounts.complete_stars_payment(payment, %{
        charge_id: charge_id,
        credits: credits,
        stars: stars,
        usd: usd
      })

    case result do
      {:ok, _} ->
        # Broadcast пользователю что платёж прошёл
        Phoenix.PubSub.broadcast(
          Messenger.PubSub,
          "user:#{payment.user_id}:lobby",
          {:payment_completed, %{
            payment_id: payment.id,
            user_id: payment.user_id,
            stars: stars,
            amount_credits: credits
          }}
        )

      {:error, reason} ->
        IO.warn("Failed to complete stars payment: #{inspect(reason)}")
    end
  end
  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(v) when is_integer(v) or is_binary(v), do: Decimal.new(v)
  defp to_decimal(v) when is_float(v), do: Decimal.from_float(v)
end