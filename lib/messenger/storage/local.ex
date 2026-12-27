defmodule Messenger.Storage.Local do
  @thumbnail_max_side 1024
  @thumbnail_quality 70
  defp base_dir, do: Application.fetch_env!(:messenger, :uploads_dir)

  def save_image(binary, media_type) do
    storage_key = Ecto.UUID.generate() <> ext_from(media_type)
    path = Path.join(base_dir(), storage_key)

    with :ok <- File.mkdir_p(base_dir()),
         :ok <- File.write(path, binary) do
      {:ok, %{
        storage_key: storage_key,
        path: path,
        url: "/images/generated/#{storage_key}",
        media_type: media_type
      }}
    end
  end

  def save_thumbnail(binary, _media_type) do
    case Image.from_binary(binary) do
      {:ok, image} ->
        try do
          thumb = Image.thumbnail!(image, @thumbnail_max_side)

          thumb_w = Image.width(thumb)
          thumb_h = Image.height(thumb)

          case Image.write(thumb, :memory, suffix: ".webp", quality: @thumbnail_quality) do
            {:ok, webp_binary} ->
              save_image(webp_binary, "image/webp")
              |> case do
                   {:ok, meta} ->
                     {:ok, Map.merge(meta, %{width: thumb_w, height: thumb_h})}
                   {:error, reason} ->
                     {:error, {:webp_encode, reason}}
                 end
            {:error, reason} ->
              {:error, {:webp_encode, reason}}
          end
        rescue
          e -> {:error, {:thumbnail, Exception.message(e)}}
        end

      {:error, reason} ->
        {:error, {:decode, reason}}
    end
  end


  #===========================================================
  #------------- ОТДАЕМ_КАРТИНКУ_КАК_РЕФЕРЕНС-----------------
  #===========================================================

  def get_reference_for_ai(storage_key) do
    case Application.get_env(:messenger, :reference_image_mode, :data_url) do
      :public_url -> reference_url(storage_key)
      :data_url -> reference_data_url(storage_key)
    end
  end

  def reference_data_url(storage_key) do
    path = Path.join(base_dir(), storage_key)

    with :ok <- check_regular_file(path),
         {:ok, binary} <- File.read(path),
         {:ok, media_type} <- media_type_from_key(storage_key) do
      {:ok, "data:#{media_type};base64,#{Base.encode64(binary)}"}
    end
  end

  def reference_url(storage_key) do
    path = Path.join(base_dir(), storage_key)

    with :ok <- check_regular_file(path) do
      base = Application.fetch_env!(:messenger, :public_base_url)
      {:ok, "#{base}/images/generated/#{storage_key}"}
    end
  end

  #===========================================================
  #--------- УДАЛЯЕМ КАРТИНКИ ПО ИХ ИДЕНТИФИКАТОРАМ ----------
  #===========================================================

  def delete_file(storage_key) when is_binary(storage_key) and storage_key != "" do
    base = base_dir() |> Path.expand()
    path = base_dir() |> Path.join(storage_key) |> Path.expand()

    if path != base and String.starts_with?(path, base <> "/") do
      case File.rm(path) do
        :ok -> :ok
        {:error, :enoent} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, :invalid_storage_key}
    end
  end

  def delete_file(_), do: {:error, :invalid_storage_key}

  defp check_regular_file(path) do
    if File.regular?(path) do
      :ok
    else
      {:error, {:reference_image_not_found, Path.basename(path)}}
    end
  end



  defp media_type_from_key(key) do
    case Path.extname(key) do
      ".webp" -> {:ok, "image/webp"}
      ".png"  -> {:ok, "image/png"}
      ".jpg"  -> {:ok, "image/jpeg"}
      ".jpeg" -> {:ok, "image/jpeg"}
      ".gif"  -> {:ok, "image/gif"}
      ext     -> {:error, {:unsupported_media_type, ext}}
    end
  end

  defp ext_from("image/jpeg"), do: ".jpg"
  defp ext_from("image/webp"), do: ".webp"
  defp ext_from("image/png"), do: ".png"
  defp ext_from(_), do: ".png"
end