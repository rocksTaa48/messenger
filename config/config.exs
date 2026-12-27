# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :messenger,
  ecto_repos: [Messenger.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :messenger, MessengerWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: MessengerWeb.ErrorHTML, json: MessengerWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Messenger.PubSub,
  live_view: [signing_salt: "Bpynpf8D"]

config :messenger, Messenger.Mailer, adapter: Swoosh.Adapters.Local

config :messenger, Oban, engine: Oban.Engines.Basic, repo: Messenger.Repo,
       queues: [default: 10, payments: 5, media_cleanup: 10],
                         plugins: [
                           {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7}, # удалять старые выполненные джобы старше 7 дней
                           {Oban.Plugins.Cron,
                             crontab: [
                               {"*/5 * * * *", Messenger.Accounts.TonScanCron}, # запускаем обзор повисших платежей TON раз в N минут
                               {"*/5 * * * *", Messenger.Accounts.ExpireStarsInvoices} # запускаем протухание повисших платежей Stars раз в N минут
                             ]}
                         ]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  messenger: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  messenger: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

config :messenger, :uploads_dir,
       Path.expand("../priv/uploads", __DIR__)

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
