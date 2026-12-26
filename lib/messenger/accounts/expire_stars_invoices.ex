defmodule Messenger.Accounts.ExpireStarsInvoices do
  @moduledoc """
  Протухает Stars-инвойсы, не оплаченные за 15 минут.
  Запускается по крону. Не трогает TON-платежи.
  """
  use Oban.Worker, queue: :payments

  import Ecto.Query
  alias Messenger.Repo
  alias Messenger.Accounts.Payment

  @ttl 15 * 60   # 15 минут

  @impl Oban.Worker
  def perform(_job) do
    cutoff = DateTime.add(DateTime.utc_now(), -@ttl, :second)

    {count, _} =
      Repo.update_all(
        from(p in Payment,
          where: p.provider == "telegram_stars",
          where: p.status in ["pending", "processing"],
          where: p.inserted_at < ^cutoff
        ),
        set: [status: "expired", updated_at: DateTime.utc_now()]
      )

    if count > 0, do: IO.puts("Expired #{count} Stars invoices")
    :ok
  end
end