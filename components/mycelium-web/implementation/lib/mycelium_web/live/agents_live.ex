defmodule Mycelium.Web.Live.AgentsLive do
  @moduledoc "Read-only list of the project's agents with owner and sandbox state."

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
    assign(socket, :agents, Queries.agents(Queries.scope(socket.assigns.current_user)))
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Agents</h1>
    <table>
      <tr><th>Name</th><th>Owner</th><th>Main</th><th>Gateway sandbox</th><th>Cached state</th></tr>
      <%= for {agent, sandbox, owner} <- @agents do %>
        <tr>
          <td>{agent.name}</td>
          <td>{owner.forge_login}</td>
          <td>{agent.is_main}</td>
          <td>{sandbox && sandbox.gateway_sandbox_name}</td>
          <td>{sandbox && sandbox.gateway_state}</td>
        </tr>
      <% end %>
    </table>
    </div>
    """
  end
end
