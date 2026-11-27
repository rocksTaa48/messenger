defmodule Messenger.CreditConverter do
  @moduledoc """
  Единственный источник правды USD <-> Credits.
  Внутри БД всё в USD (Decimal). Наружу (в API) кредиты. Пользователю никогда не отдаем сумму в USD
  """
  # 1 credit = $0.01 => 100 credits = $1
  @credits_per_usd 100
  @credits_scale 2
  @min_credit Decimal.new("0.01")
  @default_markup  Decimal.new("0.30")   # 30 %

  @doc """
  USD -> credits для Биллинга
  Не менее 0.01 кредита за любую отличную от нулевой операцию
  """
  def usd_to_credits(nil, _markup), do: Decimal.new(0)
  def usd_to_credits(%Decimal{} = usd, markup \\ @default_markup) do
    if Decimal.positive?(usd) do
      usd
      |> Decimal.mult(@credits_per_usd)
      |> Decimal.mult(Decimal.add(1, markup))
      |> Decimal.round(@credits_scale, :ceiling)
    else
      Decimal.new(0)
    end
  end

  @doc """
  USD -> credits для аудита без royalty
  """
  def usd_to_credits_raw(nil), do: Decimal.new(0)
  def usd_to_credits_raw(%Decimal{} = usd) do
    usd
    |> Decimal.mult(@credits_per_usd)
    |> Decimal.round(6, :half_up)
  end

  @doc """
  credits -> USD (для админки, ручных операций).
  """
  def credits_per_usd, do: @credits_per_usd
  def credits_to_usd(%Decimal{} = c), do: Decimal.div(c, @credits_per_usd)
  def credits_to_usd(c), do: credits_to_usd(Decimal.new(to_string(c)))
  def to_api(%Decimal{} = d), do: Decimal.to_string(d, :normal)
end