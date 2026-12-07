defmodule Mycelium.Web.Components do
  @moduledoc "Shared render fragments for the admin pages."

  use Phoenix.Component

  @doc "The admin navigation bar with the logged-in user and logout form."
  def nav(assigns) do
    ~H"""
    <nav>
      <a href="/">Dashboard</a>
      <a href="/approvals">Approvals</a>
      <a href="/connections">Connections</a>
      <a href="/agents">Agents</a>
      <a href="/users">Users</a>
      <a href="/resources">Resources</a>
      <form method="post" action="/logout">
        <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
        <button type="submit">Log out ({@current_user.forge_login})</button>
      </form>
    </nav>
    """
  end

  @doc "A flash line for action outcomes (e.g. core refusing a decision)."
  def flash_line(assigns) do
    ~H"""
    <div :if={@message} class="flash">{@message}</div>
    """
  end
end
