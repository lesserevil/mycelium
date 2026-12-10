defmodule Mycelium.Web.Live.ConnectionsLive do
  @moduledoc """
  The project's connections: create (through the management API, with the
  outcome — auto-activated or approval-queued — reported in the flash),
  revoke and close through the API's state operation.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("create", params, socket) do
    attrs = %{
      "source_id" => params["source_id"] && String.to_integer(params["source_id"]),
      "destination" => destination(params["destination"]),
      "protocol" => params["protocol"],
      "port" => present(params["port"])
    }

    case Api.call(socket.assigns.current_user, "connections.create", attrs) do
      {:ok, %{"outcome" => "auto"}} ->
        {:noreply, socket |> put_flash(:info, "Connection created (active).") |> load()}

      {:ok, %{"outcome" => "queued"}} ->
        {:noreply,
         socket
         |> put_flash(:info, "Cross-owner — an approval was queued for the destination's owner.")
         |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("transition", %{"id" => id, "state" => state}, socket) do
    attrs = %{"id" => String.to_integer(id), "state" => state}

    case Api.call(socket.assigns.current_user, "connections.state", attrs) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Connection #{state}.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case Api.call(socket.assigns.current_user, "connections.delete", %{
           "id" => String.to_integer(id)
         }) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Connection deleted.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp destination(nil), do: nil

  # An empty port field means a portless (stdio) connection.
  defp present(nil), do: nil
  defp present(""), do: nil
  defp present(value), do: String.trim(value)

  defp destination(value) do
    case String.split(value, ":", parts: 2) do
      [type, id] -> %{"type" => type, "id" => String.to_integer(id)}
      _ -> nil
    end
  end

  defp load(socket) do
    actor = socket.assigns.current_user

    socket
    |> assign_connections(actor)
    |> assign_choices(actor)
  end

  defp assign_connections(socket, actor) do
    case Api.call(actor, "connections.list") do
      {:ok, %{"connections" => connections}} -> assign(socket, :connections, connections)
      {:error, message} -> assign(socket, :connections, []) |> put_flash(:error, message)
    end
  end

  defp assign_choices(socket, actor) do
    agents =
      case Api.call(actor, "agents.list") do
        {:ok, %{"agents" => agents}} -> agents
        {:error, _} -> []
      end

    resources =
      case Api.call(actor, "resources.list") do
        {:ok, %{"resources" => resources}} -> resources
        {:error, _} -> []
      end

    assign(socket, agents: agents, resources: resources)
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Connections</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <form class="create" phx-submit="create">
        <select name="source_id" required>
          <option value="" disabled selected>from agent</option>
          <%= for agent <- @agents do %>
            <option value={agent["id"]}>{agent["name"]}</option>
          <% end %>
        </select>
        <select name="destination" required>
          <option value="" disabled selected>to</option>
          <%= for agent <- @agents do %>
            <option value={"agent:#{agent["id"]}"}>agent: {agent["name"]}</option>
          <% end %>
          <%= for resource <- @resources do %>
            <option value={"resource:#{resource["id"]}"}>resource: {resource["name"]}</option>
          <% end %>
        </select>
        <input type="text" name="protocol" placeholder="protocol" />
        <input type="text" name="port" placeholder="port (optional)" />
        <button type="submit">Connect</button>
      </form>
      <table>
        <tr><th>From</th><th>To</th><th>Protocol</th><th>Port</th><th>State</th><th>Custody</th><th></th><th></th></tr>
        <%= for connection <- @connections do %>
          <tr>
            <td>{connection["source"]}</td>
            <td>{connection["destination_type"]} #{connection["destination_id"]}</td>
            <td>{connection["protocol"]}</td>
            <td>{connection["port"]}</td>
            <td>{connection["state"]}</td>
            <td>{custody(connection["tailcat"])}</td>
            <td :if={connection["state"] == "active"}>
              <button class="danger" phx-click="transition"
                phx-value-id={connection["id"]} phx-value-state="revoked">Revoke</button>
              <button class="ghost" phx-click="transition"
                phx-value-id={connection["id"]} phx-value-state="closed">Close</button>
            </td>
            <td :if={connection["state"] != "active"}>
              <button class="danger" phx-click="delete" phx-value-id={connection["id"]}
                data-confirm="Delete this connection row?">Delete</button>
            </td>
          </tr>
        <% end %>
      </table>
    </div>
    """
  end

  defp custody(nil), do: ""
  defp custody(%{} = tailcat), do: Jason.encode!(tailcat)
end
