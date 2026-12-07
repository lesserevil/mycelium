defmodule Mycelium.Web.Live.DashboardLive do
  @moduledoc "Project summary: users, agents, resources, connections, pending approvals."

  use Mycelium.Web.Live
  alias Mycelium.Web.Components
  alias Mycelium.Web.Queries

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    scope = Queries.scope(socket.assigns.current_user)
    assign(socket, :counts, Queries.dashboard_counts(scope))
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <h1>Dashboard</h1>
    <ul>
      <li>Users: {@counts.users} ({@counts.users_approved} approved) — <a href="/users">view</a></li>
      <li>Agents: {@counts.agents} — <a href="/agents">view</a></li>
      <li>Resources: {@counts.resources} — <a href="/resources">view</a></li>
      <li>Active connections: {@counts.connections_active} — <a href="/connections">view</a></li>
      <li>Pending approvals: {@counts.approvals_pending} — <a href="/approvals">view</a></li>
    </ul>
    """
  end
end
