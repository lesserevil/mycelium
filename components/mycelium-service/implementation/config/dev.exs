import Config

config :mycelium_core, Mycelium.Core.Repo,
  database: "mycelium_dev",
  username: "mycelium",
  password: "mycelium",
  hostname: "localhost"

config :mycelium_service, http_port: 4000

# The hosted admin UI (mycelium-web). Development-only secret; operators
# supply their own secret_key_base when hosting. MYCELIUM_WEB_HOST matches
# the name the UI is reached by (the WS origin check allows it plus
# localhost loopback variants).
web_host = System.get_env("MYCELIUM_WEB_HOST") || "localhost"

origins =
  ["//" <> web_host, "//localhost", "//127.0.0.1"]
  |> Enum.uniq()
  |> Enum.map(&(&1 <> ":4001"))

config :mycelium_web, Mycelium.Web.Endpoint,
  url: [host: web_host, port: 4001],
  http: [ip: {0, 0, 0, 0}, port: 4001],
  check_origin: origins,
  adapter: Bandit.PhoenixAdapter,
  server: true,
  secret_key_base: "V3fWq8O4k3bSjWxK0k2G0eRzZbX9yQ1uT6cA5dE8fH2jL4mN7pR9sB1vC3xZ5yQ0",
  live_view: [signing_salt: "mycelium-web-0.1"],
  render_errors: [formats: [html: Mycelium.Web.ErrorHTML]]

# The address sandboxes use to reach this host (OpenShell's proxy DNS
# resolves host.openshell.internal to the gateway host).
config :mycelium_orchestration, mycelium_endpoint: "http://host.openshell.internal:4000"
