import Config

config :phoenix, :json_library, Jason
config :mycelium_core, ecto_repos: [Mycelium.Core.Repo]

config :mycelium_web, Mycelium.Web.Endpoint,
  url: [host: "localhost", port: 4001],
  http: [ip: {0, 0, 0, 0}, port: 4001],
  adapter: Bandit.PhoenixAdapter,
  server: true,
  secret_key_base: "V3fWq8O4k3bSjWxK0k2G0eRzZbX9yQ1uT6cA5dE8fH2jL4mN7pR9sB1vC3xZ5yQ0",
  live_view: [signing_salt: "mycelium-web-0.1"],
  render_errors: [formats: [html: Mycelium.Web.ErrorHTML]]

import_config "#{config_env()}.exs"
