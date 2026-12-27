defmodule Messenger.Storage do
  defp impl, do: Application.fetch_env!(:messenger, :storage_impl)

  def save_image(bin, type), do: impl().save_image(bin, type)
  def save_thumbnail(bin, type), do: impl().save_thumbnail(bin, type)
  def get_reference_for_ai(key), do: impl().get_reference_for_ai(key)
  def reference_data_url(key), do: impl().reference_data_url(key)
  def reference_url(key), do: impl().reference_url(key)
  def delete_file(key), do: impl().delete_file(key)
end