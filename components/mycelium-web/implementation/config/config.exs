import Config

config :phoenix, :json_library, Jason
config :mycelium_core, ecto_repos: [Mycelium.Core.Repo]

# The host the admin UI is served under; MYCELIUM_WEB_HOST overrides for
# deployments reached by another name (a tailnet name, an IP). The WebSocket
# origin check allows that host plus localhost loopback variants.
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

import_config "#{config_env()}.exs"
