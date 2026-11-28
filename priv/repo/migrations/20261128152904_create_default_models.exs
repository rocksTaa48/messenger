defmodule Messenger.Repo.Migrations.CreateDefaultModels do
  use Ecto.Migration

  def change do
    create table(:default_models) do
      add :metadata, :map
      add :task, :string
      add :ai_model_id, references(:ai_models, on_delete: :restrict)

      timestamps(type: :utc_datetime)
    end

    create index(:default_models, [:ai_model_id])
  end
end
