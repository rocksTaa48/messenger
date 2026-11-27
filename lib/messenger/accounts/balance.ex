defmodule Messenger.Accounts.Balance do
  use Ecto.Schema
  import Ecto.Changeset

  schema "balances" do
    field :available_credits, :decimal
    field :min_value, :decimal
    field :status, :string
    field :metadata, :map
    belongs_to :user, Messenger.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(balance, attrs) do
    balance
    |> cast(attrs, [:available_credits, :user_id, :min_value, :status])
    |> validate_required([:user_id, :available_credits])
  end
end
