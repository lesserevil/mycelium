defmodule Mycelium.Web.Live.DashboardLive do
  @moduledoc "Project summary: users, agents, resources, connections, pending approvals."

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    case Api.call(socket.assigns.current_user, "summary.get") do
      {:ok, %{"counts" => counts}} -> assign(socket, :counts, counts)
      {:error, message} -> assign(socket, :counts, %{}) |> put_flash(:error, message)
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Dashboard</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <ul class="summary">
        <li><span class="count">{@counts["users"]}</span> Users ({@counts["users_approved"]} approved) <a href="/users">view</a></li>
        <li><span class="count">{@counts["agents"]}</span> Agents <a href="/agents">view</a></li>
        <li><span class="count">{@counts["resources"]}</span> Resources <a href="/resources">view</a></li>
        <li><span class="count">{@counts["connections_active"]}</span> Active connections <a href="/connections">view</a></li>
        <li><span class="count">{@counts["approvals_pending"]}</span> Pending approvals <a href="/approvals">view</a></li>
      </ul>
    </div>
    """
  end
end
