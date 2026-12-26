defmodule Messenger.CreditConverter do
  @moduledoc """
  Единственный источник правды USD <-> Credits.
  Внутри БД всё в USD (Decimal). Наружу (в API) кредиты. Пользователю никогда не отдаем сумму в USD
  """
  # 1 credit = $0.01 => 100 credits = $1
  @credits_per_usd 100
  @credits_scale 2
  @min_credit Decimal.new("0.01")
  @stars_per_usd Decimal.new("80")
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
  def usd_to_credits_raw(usd) do
    to_decimal(usd)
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

  @doc """
  STARS -> USD
  """
  def stars_to_usd, do: @stars_per_usd
  def stars_to_usd(%Decimal{} = stars), do: Decimal.div(stars, @stars_per_usd) |> Decimal.round(0, :ceiling)
  def stars_to_usd(stars), do: stars_to_usd(Decimal.new(to_string(stars)))



  defp to_decimal(nil), do: Decimal.new(0)
  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(i) when is_integer(i), do: Decimal.new(i)
  defp to_decimal(f) when is_float(f), do: f |> Float.to_string() |> Decimal.new()
  defp to_decimal(s) when is_binary(s) do
    case Decimal.parse(String.trim(s)) do
      {d, ""} -> d
      _       -> Decimal.new(0)
    end
  end
  defp to_decimal(_), do: Decimal.new(0)
end