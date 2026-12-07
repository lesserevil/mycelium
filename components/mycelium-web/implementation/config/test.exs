import Config

# The web app is hosted: tests dispatch through the endpoint without a listener.
config :mycelium_web, Mycelium.Web.Endpoint, server: false

config :mycelium_core, Mycelium.Core.Repo,
  database: "mycelium_core_test",
  username: "mycelium",
  password: "mycelium",
  hostname: "localhost",
  pool: Ecto.Adapters.SQL.Sandbox

import_config "dev.exs"
