defmodule Mycelium.Web.Endpoint do
  @moduledoc """
  The admin UI's Phoenix endpoint (Bandit adapter).

  The consuming application supervises this module. It refuses to start
  without a consumer-supplied `secret_key_base`.
  """

  use Phoenix.Endpoint, otp_app: :mycelium_web

  @session_options [
    store: :cookie,
    key: "_mycelium_web_key",
    signing_salt: "mycelium-web-0.1-session",
    same_site: "Lax"
  ]

  # The spec requires an explicit consumer-provided secret; refuse to start
  # without it rather than falling back to a development default.
  @impl true
  def init(key) do
    case Application.get_env(:mycelium_web, __MODULE__, [])[:secret_key_base] do
      nil ->
        raise "mycelium_web: secret_key_base must be configured for #{inspect(__MODULE__)}"

      _ ->
        super(key)
    end
  end

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]]

  # Zero Node build chain: the client JS from the Hex packages' own
  # priv/static directories, plus this app's own assets at the priv root.
  plug Plug.Static, at: "/assets/phoenix", from: {:phoenix, "priv/static"}
  plug Plug.Static, at: "/assets/phoenix_live_view", from: {:phoenix_live_view, "priv/static"}
  plug Plug.Static, at: "/", from: {:mycelium_web, "priv/static"}

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Jason

  plug Plug.Session, @session_options
  plug :fetch_session
  plug Mycelium.Web.Router
end
