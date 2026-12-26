defmodule MessengerWeb.Router do
  use MessengerWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {MessengerWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug MessengerWeb.Plugs.FetchCurrentUser
  end



  pipeline :api do
    plug :accepts, ["json"]
    plug MessengerWeb.Plugs.FetchTelegramUser
  end

  scope "/api", MessengerWeb do
    pipe_through :api
    post "/upload-audio", TranscriptionController, :upload              # Отправка аудиосообщения на бэк
    post "/upload-image", ImageUploadController, :upload                # Отправка изображения на бэк
    get "/images/download/*filepath", ImageController, :download        # Скачивание исходника картинки
    post "/images/send-to-telegram", ImageController, :send_to_telegram # Постим картинку пользователю от ботана
  end

  scope "/", MessengerWeb do
    pipe_through :browser
    get "/*path", PageController, :index
    # get "/", PageController, :home
  end

  pipeline :webhook do
    plug :accepts, ["json"]
  end

  scope "/webhook", MessengerWeb do
    pipe_through :webhook
    post "/telegram", TelegramWebhookController, :handle
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:messenger, :dev_routes) do
    import Phoenix.LiveDashboard.Router
    scope "/dev" do
      pipe_through :browser
      live_dashboard "/dashboard", metrics: MessengerWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
