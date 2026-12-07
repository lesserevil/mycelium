defmodule Mycelium.Web.Queries do
  @moduledoc """
  Project-scoped reads for the admin LiveViews.

  Reads query the core schemas through the domain's Repo directly; every
  mutation stays behind `Mycelium.Core`. Every function takes the user (or
  their project_id) and returns only rows that belong to their project.
  """

  import Ecto.Query
  alias Mycelium.Core.{Agent, Approval, Connection, Repo, Resource, Sandbox, User}

  @type scope :: %{project_id: integer()}

  @doc "The scope a user is allowed to see: their own project only."
  def scope(%{project_id: project_id}), do: %{project_id: project_id}

  @doc "Dashboard counts for one project."
  def dashboard_counts(%{project_id: pid} = _scope) do
    %{
      users: count(where_users(pid)),
      users_approved: count(from(u in where_users(pid), where: u.approved)),
      agents: count(from(a in Agent, where: a.project_id == ^pid)),
      resources: count(from(r in Resource, where: r.project_id == ^pid)),
      connections_active:
        count(from(c in Connection, where: c.project_id == ^pid and c.state == :active)),
      approvals_pending:
        count(from(p in Approval, where: p.project_id == ^pid and p.status == :pending))
    }
  end

  defp where_users(pid), do: from(u in User, where: u.project_id == ^pid)

  defp count(query) do
    Repo.aggregate(query, :count, :id)
  end

  @doc "The project's users, approved first."
  def users(%{project_id: pid}) do
    Repo.all(
      from u in where_users(pid),
        order_by: [desc: u.approved, asc: u.inserted_at]
    )
  end

  @doc "The project's agents with their owner."
  def agents(%{project_id: pid}) do
    agents = Repo.all(from a in Agent, where: a.project_id == ^pid, order_by: a.name)
    sandbox_map(agents, :agent)
    |> then(fn sandboxes ->
      Enum.map(agents, fn agent ->
        {agent, Map.get(sandboxes, agent.id), Repo.get!(User, agent.owner_user_id)}
      end)
    end)
  end

  @doc "The project's resources with their sandbox."
  def resources(%{project_id: pid}) do
    resources = Repo.all(from r in Resource, where: r.project_id == ^pid, order_by: r.name)
    sandbox_map(resources, :resource)
    |> then(fn sandboxes ->
      Enum.map(resources, fn resource ->
        {resource, Map.get(sandboxes, resource.id)}
      end)
    end)
  end

  defp sandbox_map(subjects, type) do
    ids = Enum.map(subjects, & &1.id)

    Repo.all(
      from s in Sandbox,
        where: s.subject_type == ^type and s.subject_id in ^ids
    )
    |> Map.new(fn sandbox -> {sandbox.subject_id, sandbox} end)
  end

  @doc "The project's connections with source agent and approver preloaded."
  def connections(%{project_id: pid}) do
    Repo.all(
      from c in Connection,
        where: c.project_id == ^pid,
        order_by: [desc: c.inserted_at],
        preload: [:source_agent, :approved_by]
    )
  end

  @doc "The project's approvals: pending first, then decided history."
  def approvals(%{project_id: pid}) do
    Repo.all(
      from p in Approval,
        where: p.project_id == ^pid,
        order_by: [desc: p.status == :pending, desc: p.inserted_at],
        preload: [:decided_by]
    )
  end

  @doc "An approval the user may act on, scoped to their project."
  def scoped_approval(%{project_id: pid}, id) do
    Repo.one(from p in Approval, where: p.id == ^id and p.project_id == ^pid)
  end

  @doc "An active connection the user may revoke, scoped to their project."
  def scoped_active_connection(%{project_id: pid}, id) do
    Repo.one(
      from c in Connection,
        where: c.id == ^id and c.project_id == ^pid and c.state == :active
    )
  end

  @doc """
  A human-readable summary of an approval: kind plus, for connect_agents,
  the source and destination of the referenced connection.
  """
  def approval_summary(%Approval{} = approval) do
    case {approval.kind, approval.payload} do
      {:connect_agents, %{"connection_id" => connection_id}} ->
        case Repo.get(Connection, connection_id) do
          %Connection{} = connection ->
            source = Repo.get!(Agent, connection.source_agent_id)
            destination = destination_name(connection)

            "agent #{source.name} -> #{destination} (#{connection.protocol})"

          nil ->
            "connection ##{connection_id}"
        end

      {:add_resource, %{"name" => name, "kind" => kind}} ->
        "resource #{name} (#{kind})"

      {:add_agent, %{"name" => name}} ->
        "agent #{name}"

      {kind, _payload} ->
        to_string(kind)
    end
  end

  defp destination_name(%Connection{destination_type: type, destination_id: id}) do
    case type do
      :agent -> "agent #{Repo.get!(Agent, id).name}"
      :resource -> "resource #{Repo.get!(Resource, id).name}"
    end
  end
end
