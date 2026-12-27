defmodule Messenger.Accounts.PayloadParams do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  @min_stars 500
  @max_stars 100_000

  embedded_schema do
    field :stars, :integer
  end

  def build(raw_params) do
    %__MODULE__{}
    |> cast(raw_params || %{}, [:stars])
    |> validate_required([:stars])
    |> validate_number(:stars,
         greater_than_or_equal_to: @min_stars,
         less_than_or_equal_to: @max_stars,
         message: "должно быть от #{@min_stars} до #{@max_stars} звёзд"
       )
    |> apply_action(:validate)
  end
end