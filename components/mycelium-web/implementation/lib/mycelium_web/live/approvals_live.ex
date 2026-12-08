defmodule Mycelium.Web.Live.ApprovalsLive do
  @moduledoc """
  The approval queue: pending approvals with Approve/Deny, then decided
  history. Decisions go through the management API's decide operation (the
  API applies `decide_approval/3` with the authenticated user); core's
  trust rules apply unchanged — a non-owner's refusal surfaces here.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Api, Components}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("decide", %{"id" => id, "decision" => decision}, socket) do
    attrs = %{"id" => String.to_integer(id), "decision" => decision}

    case Api.call(socket.assigns.current_user, "approvals.decide", attrs) do
      {:ok, _body} ->
        {:noreply, socket |> put_flash(:info, "Approval decided.") |> load()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Refused: #{message}.")}
    end
  end

  def handle_info(:refresh, socket) do
    schedule_refresh(socket)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    case Api.call(socket.assigns.current_user, "approvals.list") do
      {:ok, %{"approvals" => approvals}} ->
        assign(socket, :approvals, approvals)

      {:error, message} ->
        assign(socket, :approvals, []) |> put_flash(:error, message)
    end
  end

  def render(assigns) do
    ~H"""
    <Components.nav current_user={@current_user} />
    <div class="page">
      <h1>Approvals</h1>
      <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
      <h2>Pending</h2>
      <table>
        <tr><th>Kind</th><th>What</th><th>Age</th><th></th></tr>
        <%= for approval <- @approvals, approval["status"] == "pending" do %>
          <tr>
            <td>{approval["kind"]}</td>
            <td>{approval["summary"]}</td>
            <td>{age(approval["inserted_at"])}</td>
            <td>
              <button phx-click="decide" phx-value-id={approval["id"]} phx-value-decision="approve">Approve</button>
              <button class="ghost" phx-click="decide" phx-value-id={approval["id"]} phx-value-decision="deny">Deny</button>
            </td>
          </tr>
        <% end %>
      </table>
      <h2>Decided</h2>
      <table>
        <tr><th>Kind</th><th>What</th><th>Decision</th><th>By</th><th>When</th></tr>
        <%= for approval <- @approvals, approval["status"] != "pending" do %>
          <tr>
            <td>{approval["kind"]}</td>
            <td>{approval["summary"]}</td>
            <td>{approval["status"]}</td>
            <td>{approval["decided_by"]}</td>
            <td>{approval["decided_at"]}</td>
          </tr>
        <% end %>
      </table>
    </div>
    """
  end

  defp age(nil), do: ""
  defp age(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, at, _} ->
        seconds = max(0, DateTime.diff(DateTime.utc_now(), at, :second))
        "#{seconds}s ago"

      _ ->
        ""
    end
  end
end
