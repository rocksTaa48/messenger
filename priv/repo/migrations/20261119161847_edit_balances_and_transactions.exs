defmodule Messenger.Repo.Migrations.EditBalancesAndTransactions do
  use Ecto.Migration

  def change do
    alter table(:transactions) do
      add :generation_id, :uuid
    end
    create unique_index(:transactions, [:generation_id])
    alter table(:balances) do
      remove :reserved_credits
    end
  end
end
