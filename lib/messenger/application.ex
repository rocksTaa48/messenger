defmodule Messenger.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Messenger.Vault,
      MessengerWeb.Telemetry,
      Messenger.Repo,
      {DNSCluster, query: Application.get_env(:messenger, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Messenger.PubSub},
      {Finch,
        name: Messenger.OpenRouterFinch,
        pools: %{"https://openrouter.ai" => [size: 30]}
      },
      :poolboy.child_spec(:openrouter_pool,
        [
          {:name, {:local, :openrouter_pool}},
          {:worker_module, Messenger.OpenRouterWorker},
          {:size, 25},        # Максимум 25 одновременных стримов
          {:max_overflow, 0}  # Строго не больше 25, лишних ставим в очередь
        ]),
      {Oban, Application.fetch_env!(:messenger, Oban)},

      {Registry, keys: :unique, name: Messenger.AgentRegistry}, # Для поиска по chat_id

      {DynamicSupervisor, name: Messenger.BillingSupervisor, strategy: :one_for_one}, # Супервизор биллинга

      {DynamicSupervisor, name: Messenger.ChatSupervisor, strategy: :one_for_one}, # Супервизор жизненного процесса чата

      {Task.Supervisor, name: Messenger.TaskSupervisor},
      MessengerWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Messenger.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    MessengerWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
