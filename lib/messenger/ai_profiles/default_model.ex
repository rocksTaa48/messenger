defmodule Messenger.AiProfiles.DefaultModel do
  use Ecto.Schema
  import Ecto.Changeset

  schema "default_models" do
    field :metadata, :map
    field :task, :string
    field :ai_model_id, :id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(default_model, attrs) do
    default_model
    |> cast(attrs, [:metadata, :ai_model_id, :task])
    |> validate_required([:task])
    |> validate_inclusion(:task, ["title", "summary", "router"])
  end
end
