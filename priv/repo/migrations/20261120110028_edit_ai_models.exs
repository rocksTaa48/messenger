defmodule Messenger.Repo.Migrations.EditAiModels do
  use Ecto.Migration

  def change do
    alter table(:ai_models) do
      add :pricing_unit, :string, default: "token" # "megapixel", "image", "second"
      add :cost_per_unit, :decimal, precision: 10, scale: 6, default: 0.0
    end
    create index(:ai_models, [:cost_per_unit])
  end
end
