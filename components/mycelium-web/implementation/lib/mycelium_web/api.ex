defmodule Mycelium.Web.Api do
  @moduledoc """
  The UI's only path to application work: the management API.

  Every call forwards the logged-in user's api_key; the manage capability
  resolves the actor, scopes the operation to the actor's project, and
  applies the core trust rules. The web component holds no domain access
  of its own — no Repo, no core context.
  """

  alias Mycelium.Manage

  @doc """
  Run one management operation as the session's user. `actor` is the
  session-derived user map carrying the forwarded `api_key`.
  """
  @spec call(map, String.t(), map) :: {:ok, map} | {:error, String.t()}
  def call(actor, operation, params \\ %{}) when is_map(actor) do
    case Manage.call(actor["api_key"], operation, params) do
      {:ok, body} -> {:ok, body}
      {:error, %{message: message}} -> {:error, message}
    end
  end
end
