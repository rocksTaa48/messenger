defmodule Messenger.Chats.DeleteChatImages do
  use Oban.Worker, queue: :media_cleanup, max_attempts: 10

  require Logger

  alias Messenger.Storage

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"keys" => keys}}) when is_list(keys) do
    failures =
      keys
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.reduce([], fn key, acc ->
        case Storage.delete_file(key) do
          :ok ->
            acc

          {:error, :invalid_storage_key} ->
            Logger.warning("Skipping invalid storage key: #{inspect(key)}")
            acc

          {:error, reason} ->
            [{key, reason} | acc]
        end
      end)

    if failures == [] do
      :ok
    else
      {:error, %{failed_keys: failures}}
    end
  end

  def perform(_job), do: :ok
end