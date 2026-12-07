defmodule Mycelium.Web.Live.ResourcesLive do
  @moduledoc "Read-only list of the project's resources with their sandbox."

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
    assign(socket, :resources, Queries.resources(Queries.scope(socket.assigns.current_user)))
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Resources</h1>
    <table>
      <tr><th>Name</th><th>Kind</th><th>Protocol</th><th>Created via</th><th>Gateway sandbox</th></tr>
      <%= for {resource, sandbox} <- @resources do %>
        <tr>
          <td>{resource.name}</td>
          <td>{resource.kind}</td>
          <td>{resource.protocol}</td>
          <td>{resource.created_via}</td>
          <td>{sandbox && sandbox.gateway_sandbox_name}</td>
        </tr>
      <% end %>
    </table>
    </div>
    """
  end
end
