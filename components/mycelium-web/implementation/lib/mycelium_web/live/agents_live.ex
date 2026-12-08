defmodule Mycelium.Web.Live.AgentsLive do
  @moduledoc """
  The project's agents: create (through the management API — the API makes
  the logged-in user the owner) and a read-only list with owner and
  sandbox state.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("create", %{"name" => name}, socket) do
    case Api.call(socket.assigns.current_user, "agents.create", %{"name" => name}) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Agent created.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("update", %{"row_id" => id, "name" => name}, socket) do
    attrs = %{"id" => String.to_integer(id), "name" => name}

    case Api.call(socket.assigns.current_user, "agents.update", attrs) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Agent renamed.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case Api.call(socket.assigns.current_user, "agents.delete", %{"id" => String.to_integer(id)}) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Agent deleted.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    case Api.call(socket.assigns.current_user, "agents.list") do
      {:ok, %{"agents" => agents}} -> assign(socket, :agents, agents)
      {:error, message} -> assign(socket, :agents, []) |> put_flash(:error, message)
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Agents</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <form class="create" phx-submit="create">
        <input type="text" name="name" placeholder="new agent name" required />
        <button type="submit">Add agent</button>
      </form>
      <table>
        <tr><th>Name</th><th>Owner</th><th>Main</th><th>Gateway sandbox</th><th>Cached state</th><th></th></tr>
        <%= for agent <- @agents do %>
          <tr>
            <td>{agent["name"]}</td>
            <td>{agent["owner"]}</td>
            <td>{agent["is_main"]}</td>
            <td>{agent["gateway_sandbox_name"]}</td>
            <td>{agent["gateway_state"]}</td>
            <td>
              <form class="inline" phx-submit="update">
                <input type="hidden" name="row_id" value={agent["id"]} />
                <input type="text" name="name" value={agent["name"]} required />
                <button class="ghost" type="submit">Rename</button>
              </form>
              <button class="danger" phx-click="delete" phx-value-id={agent["id"]}
                data-confirm="Delete this agent?">Delete</button>
            </td>
          </tr>
        <% end %>
      </table>
    </div>
    """
  end
end
