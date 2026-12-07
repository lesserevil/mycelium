defmodule Mycelium.Web.Live.ApprovalsLive do
  @moduledoc """
  The approval queue: pending approvals with Approve/Deny, then decided
  history. Decisions go through `Mycelium.Core.decide_approval/3` with the
  logged-in user as decider; core's trust rules apply unchanged.
  """

  use Mycelium.Web.Live
  alias Mycelium.Web.{Components, Queries}

  def mount(_params, _session, socket) do
    schedule_refresh(socket)
    {:ok, load(socket)}
  end

  def handle_event("decide", %{"id" => id, "decision" => decision}, socket) do
    decision = if decision == "approve", do: :approved, else: :denied
    user = socket.assigns.current_user

    case Queries.scoped_approval(user, parse_id(id)) do
      nil ->
        {:noreply, put_flash(socket, :error, "Approval not found.")}

      approval ->
        case Mycelium.Core.decide_approval(approval, user, decision) do
          {:ok, _effect} ->
            {:noreply, socket |> put_flash(:info, "Approval #{decision}.") |> load()}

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
    scope = Queries.scope(socket.assigns.current_user)
    approvals = Queries.approvals(scope)

    socket
    |> assign(:approvals, approvals)
    |> assign(:summaries, Map.new(approvals, fn a -> {a.id, Queries.approval_summary(a)} end))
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
    <h1>Approvals</h1>
    <Components.flash_line message={flash_message(@flash)} tone={flash_tone(@flash)} />
    <h2>Pending</h2>
    <table>
      <tr><th>Kind</th><th>What</th><th>Age</th><th></th></tr>
      <%= for approval <- @approvals, approval.status == :pending do %>
        <tr>
          <td>{approval.kind}</td>
          <td>{Map.get(@summaries, approval.id)}</td>
          <td>{age(approval.inserted_at)}</td>
          <td>
            <button phx-click="decide" phx-value-id={approval.id} phx-value-decision="approve">Approve</button>
            <button class="ghost" phx-click="decide" phx-value-id={approval.id} phx-value-decision="deny">Deny</button>
          </td>
        </tr>
      <% end %>
    </table>
    <h2>Decided</h2>
    <table>
      <tr><th>Kind</th><th>What</th><th>Decision</th><th>By</th><th>When</th></tr>
      <%= for approval <- @approvals, approval.status != :pending do %>
        <tr>
          <td>{approval.kind}</td>
          <td>{Map.get(@summaries, approval.id)}</td>
          <td>{approval.status}</td>
          <td>{approval.decided_by && approval.decided_by.forge_login}</td>
          <td>{approval.decided_at && DateTime.to_iso8601(approval.decided_at)}</td>
        </tr>
      <% end %>
    </table>
    </div>
    """
  end

  defp flash_message(flash) do
    flash["error"] || flash["info"]
  end

  defp flash_tone(flash) do
    if flash["error"], do: "error", else: "info"
  end

  defp age(nil), do: ""
  defp age(%DateTime{} = at) do
    seconds = max(0, DateTime.diff(DateTime.utc_now(), at, :second))
    "#{seconds}s ago"
  end
end
