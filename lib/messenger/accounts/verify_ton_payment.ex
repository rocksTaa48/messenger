defmodule Messenger.Accounts.VerifyTonPayment do
  @moduledoc """
  Поллит TonAPI, ищет входящий JettonTransfer с comment == external_order_id.
  Начисляем фактическое значение из блокчейна: кредиты от пришедшей суммы, не от инвойса.
  """
  use Oban.Worker,
      queue: :payments,
      max_attempts: 10,
      unique: [
        period: :infinity,
        states: [:available, :scheduled, :executing, :retryable],
        keys: [:payment_id]
      ]

  import Ecto.Query
  alias Messenger.Repo
  alias Messenger.Accounts
  alias Messenger.Accounts.Payment
  alias Messenger.CreditConverter

  @poll 20              # секунд между проверками
  @ttl 30 * 60          # жизнь инвойса до expired
  @min_units 1_000_000  # анти-пыль: 1 USDT. все что ниже -> игнор.

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"payment_id" => id}}) do
    p = Accounts.get_payment(id)

    if p.status in ["pending", "processing", "expired"] && p.provider == "ton_connect" do
      case find_incoming_transfer(p) do
        {:ok, event, jt} ->
          complete(p, event, jt)

        :not_found ->
          cond do
            p.status == "expired" -> :ok        # поздних нет, cron проверит ещё
            expired?(p) -> expire(p)
            true -> {:snooze, @poll}
          end

        {:api_down, sec} ->
          {:snooze, sec}                        # API лежит -> ждём

        {:config_error, status} ->
          {:error, "TonAPI HTTP #{status} — проверь ключ/адреса в конфиге"}
      end
    else
      :ok
    end
  end

  # ==========================================================
  # ----------------- Ищем платеж в цепочке ------------------
  # ==========================================================

  defp find_incoming_transfer(p) do
    with {:ok, events} <- fetch_events(p) do
      found =
        Enum.find_value(events, fn e ->
          if e["in_progress"] == false do
            case Enum.find(e["actions"] || [], fn a ->
              a["type"] == "JettonTransfer" and
              a["status"] == "ok" and
              match_transfer?(a["JettonTransfer"], p)
            end) do
              nil -> nil
              a -> {e, a["JettonTransfer"]}
            end
          end
        end)

      case found do
        {event, jt} -> {:ok, event, jt}
        nil -> :not_found
      end
    end
  end

  defp match_transfer?(jt, p) when is_map(jt) do
    jt["comment"] == p.external_order_id and
    get_in(jt, ["recipient", "address"]) == cfg(:wallet) and
    get_in(jt, ["jetton", "address"]) == cfg(:master) and
    parse_amount(jt["amount"]) >= @min_units    # анти-пыль, что-б не слали всякие микро платежи
  end

  defp match_transfer?(_, _), do: false

  defp parse_amount(amount) when is_binary(amount) do
    case Integer.parse(amount) do
      {n, ""} -> n
      _ -> -1
    end
  end

  defp parse_amount(_), do: -1

  # ==========================================================
  # ------------------- Запрос REQ HTTP ----------------------
  # ==========================================================

  defp fetch_events(p) do
    url =
      "#{cfg(:base)}/v2/accounts/#{cfg(:wallet)}/jettons/#{cfg(:master)}/history" <>
      "?limit=100&start_date=#{DateTime.to_unix(p.inserted_at)}"

    case Req.get(url,
           headers: [{"authorization", "Bearer #{cfg(:key)}"}],
           retry: :transient,
           max_retries: 3,
           receive_timeout: 10_000,
           connect_options: [timeout: 5_000]
         ) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        {:ok, body["events"] || []}

      {:ok, %Req.Response{status: 429}} ->
        {:api_down, 60}

      {:ok, %Req.Response{status: s}} when s in 500..599 ->
        {:api_down, 30}

      {:ok, %Req.Response{status: s}} ->
        {:config_error, s}

      {:error, _} ->
        {:api_down, 30}
    end
  end

  # ==========================================================
  # - кредиты по факту из блокчейна, broadcast после коммита -
  # ==========================================================

  defp complete(p, event, jt) do
    IO.inspect(p, label: "payment_completed!  OLD PAYMENT")
    IO.inspect(jt, label: "payment_completed!  JETTON")
    IO.inspect(event, label: "payment_completed!  EVENT")


    received_usdt =
      jt["amount"]
      |> parse_amount()
      |> Decimal.new()
      |> Decimal.mult(Decimal.new("0.000001"))   # units → USDT, точно, без float

    credits = CreditConverter.usd_to_credits_raw(received_usdt)

    case Accounts.crypto_payment_complete(p, event, credits, received_usdt) do
      {:ok, %{payment: payment, credit: new_balance}} ->
        Phoenix.PubSub.broadcast(
          Messenger.PubSub,
          "user:#{payment.user_id}:lobby",
          {:payment_completed,
            %{
              payment_id: payment.id,
              user_id: payment.user_id,
              tx_hash: payment.tx_hash,
              amount_credits: payment.amount_credits,
              balance: new_balance.available_credits
            }}
        )

        :ok

      {:error, :locked, :already_done, _} ->
        :ok

      {:error, :ledger, %Ecto.Changeset{} = cs, _} ->
        if Enum.any?(cs.errors, fn {_, {_, o}} -> is_list(o) and o[:constraint] == :unique end) do
          :ok                                   # unique-конфликт = уже начислено
        else
          {:error, "ledger invalid: #{inspect(cs.errors)}"}
        end

      {:error, step, reason, _} ->
        {:error, "multi failed at #{step}: #{inspect(reason)}"}   # :payment / :credit — наружу
    end
  end

  defp expire(p) do
    p |> Payment.changeset(%{status: "expired"}) |> Repo.update!()
    :ok
  end

  defp expired?(p), do: DateTime.diff(DateTime.utc_now(), p.inserted_at) > @ttl

  defp cfg(key), do: Application.fetch_env!(:messenger, :ton_payments) |> Keyword.fetch!(key)
end