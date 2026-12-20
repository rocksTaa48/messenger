defmodule Messenger.Repo.Migrations.AddUserFieldImageAiModelId do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :image_ai_model_id, references(:ai_models, on_delete: :nilify_all)
    end
    create index(:users, [:image_ai_model_id])
  end
end
