defmodule Mycelium.Web.Live.UsersLive do
  @moduledoc "Read-only list of the project's users and their approval state."

  use Mycelium.Web.Live
  alias Mycelium.Web.{Components, Queries}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    assign(socket, :users, Queries.users(Queries.scope(socket.assigns.current_user)))
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Users</h1>
    <table>
      <tr><th>Forge login</th><th>Approved</th><th>Joined</th></tr>
      <%= for user <- @users do %>
        <tr>
          <td>{user.forge_login}</td>
          <td>{user.approved}</td>
          <td>{DateTime.to_iso8601(user.inserted_at)}</td>
        </tr>
      <% end %>
    </table>
    </div>
    """
  end
end
