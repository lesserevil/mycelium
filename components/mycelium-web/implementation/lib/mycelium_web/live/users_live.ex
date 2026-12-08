defmodule Mycelium.Web.Live.UsersLive do
  @moduledoc """
  The project's users: create (through the management API — the API makes
  the logged-in user the approving user) and a read-only list with
  approval state.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("create", %{"forge_login" => login}, socket) do
    case Api.call(socket.assigns.current_user, "users.create", %{"forge_login" => login}) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "User created.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("update", %{"row_id" => id, "forge_login" => login}, socket) do
    attrs = %{"id" => String.to_integer(id), "forge_login" => login}

    case Api.call(socket.assigns.current_user, "users.update", attrs) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "User renamed.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    case Api.call(socket.assigns.current_user, "users.delete", %{"id" => String.to_integer(id)}) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "User deleted.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    case Api.call(socket.assigns.current_user, "users.list") do
      {:ok, %{"users" => users}} -> assign(socket, :users, users)
      {:error, message} -> assign(socket, :users, []) |> put_flash(:error, message)
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Users</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <form class="create" phx-submit="create">
        <input type="text" name="forge_login" placeholder="new user's forge login" required />
        <button type="submit">Add user</button>
      </form>
      <table>
        <tr><th>Forge login</th><th>Approved</th><th>Joined</th><th></th></tr>
        <%= for user <- @users do %>
          <tr>
            <td>{user["forge_login"]}</td>
            <td>{user["approved"]}</td>
            <td>{user["inserted_at"]}</td>
            <td>
              <form class="inline" phx-submit="update">
                <input type="hidden" name="row_id" value={user["id"]} />
                <input type="text" name="forge_login" value={user["forge_login"]} required />
                <button class="ghost" type="submit">Rename</button>
              </form>
              <button class="danger" phx-click="delete" phx-value-id={user["id"]}
                data-confirm="Delete this user?">Delete</button>
            </td>
          </tr>
        <% end %>
      </table>
    </div>
    """
  end
end
