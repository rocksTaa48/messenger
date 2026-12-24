defmodule Messenger.Repo.Migrations.AddPaymentIdInToLedgers do
  use Ecto.Migration

  def change do
    alter table(:ledgers) do
      add :payment_id, references(:payments, on_delete: :delete_all)
    end
    create unique_index(:ledgers, [:payment_id])
  end
end
