defmodule Mycelium.Web.Router do
  @moduledoc """
  The admin UI's routes: the api_key login/logout plus the live_session-scoped
  admin LiveViews.
  """

  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", Mycelium.Web do
    pipe_through :browser

    get "/login", SessionController, :new
    post "/login", SessionController, :create
    post "/logout", SessionController, :delete
  end

  scope "/", Mycelium.Web.Live do
    pipe_through :browser

    live_session :admin,
      layout: {Mycelium.Web.Layouts, :app},
      root_layout: {Mycelium.Web.Layouts, :root},
      on_mount: {Mycelium.Web.Auth, :ensure_user} do
      live "/", DashboardLive
      live "/approvals", ApprovalsLive
      live "/connections", ConnectionsLive
      live "/agents", AgentsLive
      live "/users", UsersLive
      live "/resources", ResourcesLive
    end
  end
end
