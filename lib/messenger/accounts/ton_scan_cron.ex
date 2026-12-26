defmodule Messenger.Accounts.TonScanCron do
  alias Messenger.Accounts
  alias Messenger.Accounts.VerifyTonPayment
  use Oban.Worker, queue: :payments
  def perform(_job) do
    Accounts.get_stuck_ton_payments()
    |> Enum.each(fn p -> %{payment_id: p.id}
                         |> VerifyTonPayment.new()
                         |> Oban.insert()
    end)
    :ok
  end
end