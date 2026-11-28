import Config

config :mycelium_core, Mycelium.Core.Repo,
  database: "mycelium_dev",
  username: "mycelium",
  password: "mycelium",
  hostname: "localhost"

config :mycelium_service, http_port: 4000

# The address sandboxes use to reach this host (OpenShell's proxy DNS
# resolves host.openshell.internal to the gateway host).
config :mycelium_orchestration, mycelium_endpoint: "http://host.openshell.internal:4000"
