defmodule MyceliumService.Application do
  @moduledoc """
  The running Mycelium service: the core domain's Repo plus the
  supervisor-protocol HTTP endpoint.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Mycelium.Core.Repo,
      # The gateway client (openshell capability) needs its own client
      # supervisor running in the host tree.
      {DynamicSupervisor, name: GRPC.Client.Supervisor},
      {Bandit,
       plug: Mycelium.Service.Endpoint,
       port: Application.get_env(:mycelium_service, :http_port, 4000)},
      # The admin UI endpoint, hosted but with its own failure domain:
      # one_for_one restarts each listener independently.
      Mycelium.Web.Endpoint
    ]

    opts = [strategy: :one_for_one, name: MyceliumService.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
