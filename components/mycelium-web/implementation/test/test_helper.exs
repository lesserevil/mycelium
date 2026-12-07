# The web app is hosted (no application module); start the domain's Repo the
# way the consuming application would, migrate, and sandbox it per test.
case Mycelium.Core.Repo.start_link() do
  {:ok, _} -> :ok
  {:error, {:already_started, _}} -> :ok
end

path = Application.app_dir(:mycelium_core, "priv/repo/migrations")
Ecto.Migrator.run(Mycelium.Core.Repo, path, :up, all: true)

Ecto.Adapters.SQL.Sandbox.mode(Mycelium.Core.Repo, :manual)

# ConnTest/LiveViewTest dispatch needs the endpoint's supervision (config
# cache); server: false in test config keeps it from listening.
case Mycelium.Web.Endpoint.start_link() do
  {:ok, _} -> :ok
  {:error, {:already_started, _}} -> :ok
end

ExUnit.start()
