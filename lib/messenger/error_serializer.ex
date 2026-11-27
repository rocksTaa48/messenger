defmodule Messenger.ErrorSerializer do
  @moduledoc """
  Превращает Elixir-ошибки в безопасный для JSON формат {code, message}.
  """

  @spec serialize(any()) :: %{required(String.t()) => any()}
  def serialize(:insufficient_funds) do
    %{"code" => "insufficient_funds", "message" => "Недостаточно средств на балансе."}
  end

  def serialize(:billing_unavailable) do
    %{"code" => "billing_unavailable", "message" => "Сервис биллинга временно недоступен."}
  end

  def serialize(:timeout) do
    %{"code" => "timeout", "message" => "Превышено время ожидания ответа."}
  end

  def serialize({:http, 401}) do
    %{"code" => "unauthorized", "message" => "Ошибка авторизации."}
  end

  def serialize({:http, 429}) do
    %{"code" => "rate_limited", "message" => "Слишком много запросов. Подождите."}
  end

  def serialize({:http, code}) when code >= 500 do
    %{"code" => "provider_error", "message" => "Временная ошибка на стороне провайдера."}
  end

  def serialize({:http, code}) do
    %{"code" => "http_error", "message" => "Ошибка HTTP запроса: #{code}"}
  end

  def serialize({:network_error, _reason}) do
    %{"code" => "network_error", "message" => "Проблема с сетевым соединением."}
  end

  def serialize(%Ecto.Changeset{} = changeset) do
    # Превращаем ошибки ченджсета в понятный словарь { "field" => ["ошибка"] }
    errors = Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)

    %{"code" => "validation_error", "message" => "Ошибка валидации данных", "details" => errors}
  end

  # === FALLBACK ===
  def serialize(reason) do
    debug_msg =
      cond do
        is_tuple(reason) -> inspect(reason)
        is_atom(reason) -> Atom.to_string(reason)
        true -> to_string(reason)
      end

    %{"code" => "unknown_error", "message" => "Произошла непредвиденная ошибка", "debug" => debug_msg}
  end
end