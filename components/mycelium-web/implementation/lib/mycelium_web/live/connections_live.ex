defmodule Mycelium.Web.Live.ConnectionsLive do
  @moduledoc """
  The project's connections with their state; active ones can be revoked
  through `Mycelium.Core.set_connection_state/3`.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Components, Queries}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    id = parse_id(id)
    user = socket.assigns.current_user

    case Queries.scoped_active_connection(user, id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Connection not found or not active.")}

      connection ->
        case Mycelium.Core.set_connection_state(connection, :revoked) do
          {:ok, _connection} ->
            {:noreply, socket |> put_flash(:info, "Connection revoked.") |> load()}

          {:error, changeset} ->
            {:noreply, put_flash(socket, :error, "Refused: #{changeset_message(changeset)}.")}
        end
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    assign(socket, :connections, Queries.connections(Queries.scope(socket.assigns.current_user)))
  end

  defp parse_id(id) do
    case Integer.parse(id) do
      {int, ""} -> int
      _ -> -1
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Connections</h1>
    <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
    <table>
      <tr><th>From</th><th>To</th><th>Protocol</th><th>State</th><th>Custody</th><th></th></tr>
      <%= for connection <- @connections do %>
        <tr>
          <td>{connection.source_agent.name}</td>
          <td>{connection.destination_type} #{connection.destination_id}</td>
          <td>{connection.protocol}</td>
          <td>{connection.state}</td>
          <td>{custody(connection.tailcat)}</td>
          <td>
            <button :if={connection.state == :active}
              phx-click="revoke" phx-value-id={connection.id}>Revoke</button>
          </td>
        </tr>
      <% end %>
    </table>
    </div>
    """
  end

  defp flash_message(flash), do: flash["error"] || flash["info"]

  defp flash_tone(flash), do: if(flash["error"], do: "error", else: "info")

  defp custody(nil), do: ""
  defp custody(%{} = tailcat), do: Jason.encode!(tailcat)
end
