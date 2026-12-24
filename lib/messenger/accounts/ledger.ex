defmodule Messenger.Accounts.Ledger do
  use Ecto.Schema
  import Ecto.Changeset

  schema "ledgers" do
    field :type, :string
    # "charge" сжигание кредитов с баланса
    # "refound" возврат средств
    # "adjustment" ручная правка баланса администратором
    # "top_up" покупка кредитов (TON, Stars, other's Crypto)
    field :amount_credits, :decimal
    field :description, :string
    field :metadata, :map
    belongs_to :payment_id, Messenger.Accounts.Payment
    belongs_to :user, Messenger.Accounts.User


    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(ledger, attrs) do
    ledger
    |> cast(attrs, [:user_id, :payment_id, :type, :amount_credits, :description, :metadata])
    |> validate_inclusion(:purpose, [
    "charge",
    "refound",
    "adjustment",
    "top_up"
    ])
    |> validate_required([:user_id, :type, :amount_credits])
  end
end
