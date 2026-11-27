defmodule Messenger.ErrorSerializer do
  @moduledoc """
  Единая точка входа для превращения любых Elixir-ошибок в человекочитаемую строку.
  """

  @spec serialize(any()) :: String.t()
  def serialize(reason) do
    case reason do
      :insufficient_funds ->
        "Недостаточно средств на балансе."

      :billing_unavailable ->
        "Сервис биллинга временно недоступен. Попробуйте позже."

      :already_generating ->
        "Генерация уже запущена. Подождите."

      {:http, 401} ->
        "Проблема с доступом к AI. Обратитесь в поддержку."

      {:http, 402} ->
        "Закончились кредиты на генерацию. Пополните баланс."

      {:http, 429} ->
        "Слишком много запросов. Подождите минуту."

      {:http, code} when is_integer(code) and code >= 500 ->
        "Сервис временно недоступен. Попробуйте позже."

      {:http, _} ->
        "Ошибка при обработке запроса."

      {:network_error, _} ->
        "Проблема с сетевым соединением."

      :rate_limited ->
        "Слишком много запросов."

      :timeout ->
        "Превышено время ожидания ответа."

      :empty_response ->
        "AI вернул пустой ответ."

      :ai_unavailable ->
        "AI сервис временно недоступен. Попробуйте позже."

      :missing_prompt_key ->
        "Некорректный ответ от AI. Обратитесь в поддержку."

      :invalid_json_content ->
        "Некорректный формат ответа от AI."

      {:max_retries_exceeded, _inner_reason} ->
        "Превышено количество попыток. Попробуйте позже."

      :max_retries_exceeded ->
        "Превышено количество попыток. Попробуйте позже."

      {:storage_error, _} ->
        "Не удалось сохранить результат."

      {:finalize_failed, _} ->
        "Ошибка при сохранении результата. Обратитесь в поддержку."

      :finalize_failed ->
        "Ошибка при сохранении результата. Обратитесь в поддержку."

      # === Валидация ===
      %Ecto.Changeset{} = changeset ->
        errors =
          Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
            Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
              opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
            end)
          end)
          |> Enum.map_join("; ", fn {field, msgs} -> "#{field}: #{Enum.join(msgs, ", ")}" end)

        if errors == "", do: "Ошибка валидации данных.", else: "Ошибка валидации: #{errors}"

      # === Краши ===
      {:crash, message} when is_binary(message) ->
        "Произошла ошибка: #{message}"

      {:crash, _} ->
        "Произошла непредвиденная ошибка."

      # === FALLBACK ===
      _ ->
        debug_msg =
          cond do
            is_tuple(reason) -> inspect(reason)
            is_atom(reason) -> Atom.to_string(reason)
            is_binary(reason) -> reason
            true -> inspect(reason)
          end

        # Для dev/test логируем, не теряем информацию о новых ошибках
        if Application.get_env(:messenger, :env) in [:dev, :test] do
          require Logger
          Logger.warning("[ErrorSerializer] Unhandled error type: #{inspect(reason)}")
        end

        "Произошла непредвиденная ошибка.#{if debug_msg != "", do: " (#{debug_msg})", else: ""}"
    end
  end
end