defmodule MessengerWeb.ImageUploadController do
  alias Messenger.Chats.PayloadParams
  alias Messenger.Chats.MessageSender
  alias Messenger.Storage
  use MessengerWeb, :controller
  require Logger

  def upload(conn, %{"image" => %Plug.Upload{} = upload} = params) do
    IO.inspect(params, label: "!---------------->IMAGE_UPLOADING_PARAMS<----------------!")
    current_user = conn.assigns.current_user

    is_image_session =
      case Map.get(params, "is_image_session") do
        "true" -> true
        _ -> false
      end

    binary = File.read!(upload.path)

    # Делаем thumb и сохраняем
    case Storage.save_thumbnail(binary, upload.content_type) do
      {:ok, image} -> image
        precompleted_params = %{
          "text"                => params["text"],
          "temp_id"             => params["temp_id"],
          "chat_id"             => params["chat_id"],
          "ai_model_id"         => params["ai_model_id"],
          "image_ai_model_id"   => params["image_ai_model_id"],
          "is_image_session"    => is_image_session,
          "thumb_storage_key"   => image.storage_key,
          "image_width"         => image.width,
          "image_height"        => image.height,
          "profile_overrides"   => params["profile_overrides"] || %{}
        }

        # Передаем в воркер
        with {:ok, data} <- PayloadParams.build(precompleted_params),
             {:ok, pid} <- MessageSender.create_message(current_user, data) do
          Logger.info("Image generation task started: #{inspect(pid)}")
          json(conn, %{status: "ok", text: "Endpoint done"})
        else
          {:error, %Ecto.Changeset{} = cs} ->
            Logger.error("Invalid params: #{inspect(cs.errors)}")
            conn |> put_status(422) |> json(%{status: "error", errors: cs.errors})
          {:error, reason} ->
            Logger.error("Failed to start generation: #{inspect(reason)}")
            conn |> put_status(500) |> json(%{status: "error"})
        end

      {:error, reason} ->
        Logger.error("Image processing failed: #{inspect(reason)}")
        conn |> put_status(500) |> json(%{status: "error", reason: "processing_failed"})
    end
  end
end