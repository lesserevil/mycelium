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
    <div class="page">
      <h1>Dashboard</h1>
      <ul class="summary">
        <li><span class="count">{@counts.users}</span> Users ({@counts.users_approved} approved) <a href="/users">view</a></li>
        <li><span class="count">{@counts.agents}</span> Agents <a href="/agents">view</a></li>
        <li><span class="count">{@counts.resources}</span> Resources <a href="/resources">view</a></li>
        <li><span class="count">{@counts.connections_active}</span> Active connections <a href="/connections">view</a></li>
        <li><span class="count">{@counts.approvals_pending}</span> Pending approvals <a href="/approvals">view</a></li>
      </ul>
    </div>
    """
  end
end
