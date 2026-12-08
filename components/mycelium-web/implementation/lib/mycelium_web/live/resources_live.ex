defmodule Mycelium.Web.Live.ResourcesLive do
  @moduledoc """
  The project's resources: create (through the management API, requested by
  a project agent chosen in the form) and a read-only list with sandbox.

  The flash reports the API's outcome: the resource created by policy or an
  `add_resource` approval queued.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("create", params, socket) do
    attrs = %{
      "name" => params["name"],
      "kind" => params["kind"],
      "protocol" => params["protocol"],
      "image" => params["image"],
      "agent_id" => params["agent_id"] && String.to_integer(params["agent_id"])
    }

    case Api.call(socket.assigns.current_user, "resources.create", attrs) do
      {:ok, %{"outcome" => "policy_auto"}} ->
        {:noreply, socket |> put_flash(:info, "Resource created.") |> load()}

      {:ok, %{"outcome" => "queued"}} ->
        {:noreply,
         socket
         |> put_flash(:info, "Outside policy — an approval was queued for review.")
         |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("update", params, socket) do
    attrs = %{
      "id" => params["row_id"] && String.to_integer(params["row_id"]),
      "name" => params["name"],
      "kind" => params["kind"],
      "protocol" => params["protocol"]
    }

    case Api.call(socket.assigns.current_user, "resources.update", attrs) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Resource updated.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case Api.call(socket.assigns.current_user, "resources.delete", %{
           "id" => String.to_integer(id)
         }) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Resource deleted.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    actor = socket.assigns.current_user

    socket
    |> assign_resources(actor)
    |> assign_agents(actor)
  end

  defp assign_resources(socket, actor) do
    case Api.call(actor, "resources.list") do
      {:ok, %{"resources" => resources}} -> assign(socket, :resources, resources)
      {:error, message} -> assign(socket, :resources, []) |> put_flash(:error, message)
    end
  end

  defp assign_agents(socket, actor) do
    case Api.call(actor, "agents.list") do
      {:ok, %{"agents" => agents}} -> assign(socket, :agents, agents)
      {:error, _} -> assign(socket, :agents, [])
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Resources</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <form class="create" phx-submit="create">
        <input type="text" name="name" placeholder="name" required />
        <input type="text" name="kind" placeholder="kind" />
        <input type="text" name="protocol" placeholder="protocol" />
        <input type="text" name="image" placeholder="image" />
        <select name="agent_id" required>
          <option value="" disabled selected>requesting agent</option>
          <%= for agent <- @agents do %>
            <option value={agent["id"]}>{agent["name"]}</option>
          <% end %>
        </select>
        <button type="submit">Add resource</button>
      </form>
      <table>
        <tr><th>Name</th><th>Kind</th><th>Protocol</th><th>Created via</th><th>Gateway sandbox</th><th></th></tr>
        <%= for resource <- @resources do %>
          <tr>
            <td>{resource["name"]}</td>
            <td>{resource["kind"]}</td>
            <td>{resource["protocol"]}</td>
            <td>{resource["created_via"]}</td>
            <td>{resource["gateway_sandbox_name"]}</td>
            <td>
              <form class="inline" phx-submit="update">
                <input type="hidden" name="row_id" value={resource["id"]} />
                <input type="text" name="name" value={resource["name"]} required />
                <input type="text" name="kind" value={resource["kind"]} />
                <input type="text" name="protocol" value={resource["protocol"]} />
                <button class="ghost" type="submit">Save</button>
              </form>
              <button class="danger" phx-click="delete" phx-value-id={resource["id"]}
                data-confirm="Delete this resource?">Delete</button>
            </td>
          </tr>
        <% end %>
      </table>
    </div>
    """
  end
end
