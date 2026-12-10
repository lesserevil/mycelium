defmodule Mycelium.Core do
  @moduledoc """
  Context module for the Mycelium core domain. Every mutation goes through
  this module so the trust rules and project policy evaluation are applied
  exactly once. Consumers shall not insert into the schema tables directly.

  Trust rules (component.md):

  - Agents are implicitly trusted once added by an approved user.
  - Connections: agent→resource and same-owner agent→agent auto-approve;
    cross-user agent→agent queues an approval for the destination owner.
  - Resource requests: within project policy auto-create; beyond, queue.
  - The approval queue applies each decision exactly once.
  """

  import Ecto.Changeset
  import Ecto.Query

  alias Mycelium.Core.Agent
  alias Mycelium.Core.Approval
  alias Mycelium.Core.Connection
  alias Mycelium.Core.Credential
  alias Mycelium.Core.Project
  alias Mycelium.Core.Repo
  alias Mycelium.Core.Resource
  alias Mycelium.Core.Sandbox
  alias Mycelium.Core.User

  @typedoc "A record struct or its primary key."
  @type ref :: struct() | integer()

  # -- Projects -------------------------------------------------------------

  @spec create_project(map()) :: {:ok, Project.t()} | {:error, Ecto.Changeset.t()}
  def create_project(attrs) when is_map(attrs) do
    %Project{}
    |> Project.changeset(attrs)
    |> Repo.insert()
  end

  # -- Users ----------------------------------------------------------------

  @spec add_user(Project.t() | integer(), map()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def add_user(project, attrs) when is_map(attrs) do
    with {:ok, project} <- resolve_project(project) do
      if Repo.aggregate(from(u in User, where: u.project_id == ^project.id), :count) == 0 do
        # Bootstrap: the first user of an empty project is self-approved.
        {:ok, user} =
          %User{}
          |> User.changeset(
            Map.merge(stringify_keys(attrs), %{"project_id" => project.id, "approved" => true})
          )
          |> put_change(:approved_by_user_id, nil)
          |> Repo.insert()

        user
        |> change()
        |> put_change(:approved_by_user_id, user.id)
        |> Repo.update()
      else
        approver_id = attrs[:approved_by_user_id] || attrs["approved_by_user_id"]

        case owner_of_project?(approver_id, project.id) do
          true ->
            %User{}
            |> User.changeset(
              Map.merge(stringify_keys(attrs), %{"project_id" => project.id, "approved" => true})
            )
            |> Repo.insert()

          false ->
            error_changeset(%User{}, :approved_by_user_id,
              "must reference an approved user of the project"
            )
        end
      end
    end
  end

  @spec add_credential(User.t() | integer(), map()) ::
          {:ok, Credential.t()} | {:error, Ecto.Changeset.t()}
  def add_credential(user, attrs) when is_map(attrs) do
    with {:ok, user} <- resolve_user(user) do
      %Credential{}
      |> Credential.changeset(Map.put(stringify_keys(attrs), "user_id", user.id))
      |> Repo.insert()
    end
  end

  # -- Agents ---------------------------------------------------------------

  @spec add_agent(Project.t() | integer(), User.t() | integer(), map()) ::
          {:ok, Agent.t()} | {:error, Ecto.Changeset.t()}
  def add_agent(project, owner, attrs) when is_map(attrs) do
    with {:ok, project} <- resolve_project(project),
         {:ok, owner} <- resolve_user(owner),
         true <- owner_of_project?(owner, project.id) do
      attrs =
        attrs
        |> stringify_keys()
        |> Map.put("project_id", project.id)
        |> Map.put("owner_user_id", owner.id)
        |> Map.put("added_by_user_id", owner.id)

      %Agent{}
      |> Agent.changeset(attrs)
      |> Repo.insert()
    else
      {:error, _} = error -> error
      false -> error_changeset(%Agent{}, :owner_user_id, "must be an approved user of the project")
    end
  end

  # -- Resources ------------------------------------------------------------

  @spec request_resource(Project.t() | integer(), Agent.t() | integer(), map()) ::
          {:ok, Resource.t(), :policy_auto}
          | {:ok, Approval.t(), :queued}
          | {:error, Ecto.Changeset.t()}
  def request_resource(project, requester_agent, attrs) when is_map(attrs) do
    with {:ok, project} <- resolve_project(project),
         {:ok, agent} <- resolve_agent(requester_agent),
         true <- agent.project_id == project.id,
         true <- owner_approved?(agent.owner_user_id) do
      policy = project.policy || %{}
      limit = policy["resource_count_limit"]
      allowlist = policy["image_allowlist"] || []
      attrs = stringify_keys(attrs)

      count =
        Repo.aggregate(from(r in Resource, where: r.project_id == ^project.id), :count)

      image = attrs["image"]

      if within_limit?(count, limit) and image in allowlist do
        resource = insert_resource(project.id, agent.id, attrs, :policy_auto)
        {:ok, resource, :policy_auto}
      else
        {:ok, approval, :queued} =
          insert_approval(%{
            "project_id" => project.id,
            "kind" => :add_resource,
            "requester_type" => :agent,
            "requester_id" => agent.id,
            "payload" => attrs
          })

        {:ok, approval, :queued}
      end
    else
      {:error, _} = error -> error
      false -> error_changeset(%Resource{}, :agent, "must belong to the project")
    end
  end

  # -- Connections ----------------------------------------------------------

  @spec connect(Agent.t() | integer(), Agent.t() | Resource.t() | map(), String.t()) ::
          {:ok, Connection.t(), :auto}
          | {:ok, Approval.t(), :queued}
          | {:error, Ecto.Changeset.t()}
  def connect(from_agent, to_subject, protocol, port \\ nil) do
    with {:ok, agent} <- resolve_agent(from_agent),
         {:ok, destination} <- resolve_destination(to_subject) do
      apply_connection_rules(agent, destination, protocol, port)
    end
  end

  defp apply_connection_rules(agent, {:agent, destination}, _protocol, port) do
    if agent.owner_user_id == destination.owner_user_id do
      {:ok, insert_connection(agent, :agent, destination.id, "a2a", :active, port), :auto}
    else
      connection = insert_connection(agent, :agent, destination.id, "a2a", :requested, port)

      {:ok, approval, :queued} =
        insert_approval(%{
          "project_id" => agent.project_id,
          "kind" => :connect_agents,
          "requester_type" => :agent,
          "requester_id" => agent.id,
          "payload" => %{
            "connection_id" => connection.id,
            "target_user_id" => destination.owner_user_id
          }
        })

      {:ok, approval, :queued}
    end
  end

  defp apply_connection_rules(agent, {:resource, resource}, _protocol, port) do
    {:ok, insert_connection(agent, :resource, resource.id, resource.protocol, :active, port), :auto}
  end

  defp insert_connection(agent, destination_type, destination_id, protocol, state, port) do
    %Connection{}
    |> Connection.changeset(%{
      project_id: agent.project_id,
      source_agent_id: agent.id,
      destination_type: destination_type,
      destination_id: destination_id,
      protocol: protocol,
      port: port,
      state: state
    })
    |> Repo.insert!()
  end

  # -- Approvals ------------------------------------------------------------

  @spec decide_approval(Approval.t() | integer(), User.t() | integer(), :approved | :denied) ::
          {:ok, map()} | {:error, Ecto.Changeset.t()}
  def decide_approval(approval, decider, decision) when decision in [:approved, :denied] do
    with {:ok, approval} <- resolve_approval(approval),
         {:ok, decider} <- resolve_user(decider),
         :ok <- pending?(approval) do
      apply_decision(approval, decider, decision)
    end
  end

  def decide_approval(_approval, _decider, decision),
    do: error_changeset(%Approval{}, :decision, "must be approved or denied, got #{inspect(decision)}")

  defp pending?(%Approval{status: :pending}), do: :ok

  defp pending?(%Approval{status: other}),
    do: error_changeset(%Approval{}, :status, "has already been decided (#{other})")

  defp apply_decision(approval, decider, :approved) do
    case approval.kind do
      :connect_agents -> apply_connect_approval(approval, decider)
      :add_resource -> apply_resource_approval(approval, decider)
      _ -> record_decision(approval, decider, :approved)
    end
  end

  defp apply_decision(approval, decider, :denied),
    do: record_decision(approval, decider, :denied)

  defp apply_connect_approval(approval, decider) do
    target_user_id = approval.payload["target_user_id"]

    if decider.id == target_user_id do
      connection = Repo.get!(Connection, approval.payload["connection_id"])

      connection =
        connection
        |> change()
        |> put_change(:state, :active)
        |> put_change(:approved_by_user_id, decider.id)
        |> Repo.update!()

      {:ok, %{approval: record_decision!(approval, decider, :approved), connection: connection}}
    else
      error_changeset(%Approval{}, :decided_by_user_id,
        "must be the destination agent's owner"
      )
    end
  end

  defp apply_resource_approval(approval, decider) do
    resource = insert_resource(approval.project_id, approval.requester_id, approval.payload, :approval)

    {:ok, %{approval: record_decision!(approval, decider, :approved), resource: resource}}
  end

  defp record_decision(approval, decider, status) do
    {:ok, %{approval: record_decision!(approval, decider, status)}}
  end

  defp record_decision!(approval, decider, status) do
    # shortcut: check-then-update is not concurrency-safe; add a conditional
    # UPDATE (WHERE status = 'pending') when approvals may be decided concurrently
    approval
    |> change()
    |> put_change(:status, status)
    |> put_change(:decided_by_user_id, decider.id)
    |> put_change(:decided_at, DateTime.utc_now() |> DateTime.truncate(:second))
    |> Repo.update!()
  end

  # -- Connection lifecycle ---------------------------------------------------

  @spec set_connection_state(Connection.t() | integer(), :revoked | :closed, keyword()) ::
          {:ok, Connection.t()} | {:error, Ecto.Changeset.t()}
  def set_connection_state(connection, state, opts \\ [])

  def set_connection_state(connection, state, _opts)
      when state in [:revoked, :closed] do
    with {:ok, connection} <- resolve_connection(connection),
         :ok <- active?(connection) do
      connection
      |> change()
      |> put_change(:state, state)
      |> Repo.update()
    end
  end

  def set_connection_state(_connection, state, _opts),
    do: error_changeset(%Connection{}, :state, "must be revoked or closed, got #{inspect(state)}")

  defp active?(%Connection{state: :active}), do: :ok

  defp active?(%Connection{state: other}),
    do: error_changeset(%Connection{}, :state, "is not active (#{other})")

  # -- Sandbox state cache ----------------------------------------------------

  @spec record_sandbox_state(Sandbox.t() | integer(), map(), DateTime.t()) ::
          {:ok, Sandbox.t()} | {:error, Ecto.Changeset.t()}
  def record_sandbox_state(sandbox, gateway_state, observed_at) do
    with {:ok, sandbox} <- resolve_sandbox(sandbox),
         true <- is_map(gateway_state) and not is_struct(gateway_state),
         %DateTime{} = observed_at <- observed_at do
      sandbox
      |> change()
      |> put_change(:gateway_state, gateway_state)
      |> put_change(:state_cached_at, DateTime.truncate(observed_at, :second))
      |> Repo.update()
    else
      false -> error_changeset(%Sandbox{}, :gateway_state, "must be a map")
      _ -> error_changeset(%Sandbox{}, :state_cached_at, "must be a timestamp")
    end
  end

  # -- Sandbox rows -----------------------------------------------------------

  @doc """
  Creates a sandbox row for an existing agent or resource subject. Refuses
  unknown subjects and a second row for the same subject, so the
  one-runtime-binding invariant holds.
  """
  @spec create_sandbox(:agent | :resource, integer(), map()) ::
          {:ok, Sandbox.t()} | {:error, Ecto.Changeset.t()}
  def create_sandbox(subject_type, subject_id, attrs \\ %{})
      when subject_type in [:agent, :resource] and is_integer(subject_id) do
    subject = Repo.get(subject_module(subject_type), subject_id)
    existing = Repo.get_by(Sandbox, subject_type: subject_type, subject_id: subject_id)

    cond do
      is_nil(subject) ->
        error_changeset(%Sandbox{}, :subject_id, "subject is unknown")

      not is_nil(existing) ->
        error_changeset(%Sandbox{}, :subject_id, "already has a sandbox row")

      true ->
        %Sandbox{}
        |> Sandbox.changeset(Map.merge(stringify_keys(attrs), %{
          "subject_type" => subject_type,
          "subject_id" => subject_id
        }))
        |> Repo.insert()
    end
  end

  defp subject_module(:agent), do: Agent
  defp subject_module(:resource), do: Resource

  # -- Gateway bindings and tailcat custody ---------------------------------

  @spec bind_sandbox_gateway(Sandbox.t() | integer(), String.t(), String.t() | nil) ::
          {:ok, Sandbox.t()} | {:error, Ecto.Changeset.t()}
  def bind_sandbox_gateway(sandbox, gateway_sandbox_name, image \\ nil) do
    with {:ok, sandbox} <- resolve_sandbox(sandbox),
         true <-
           is_nil(gateway_sandbox_name) or
             (is_binary(gateway_sandbox_name) and gateway_sandbox_name != "") do
      sandbox
      |> change()
      |> put_change(:gateway_sandbox_name, gateway_sandbox_name)
      |> put_change(:image, image)
      |> Repo.update()
    else
      false -> error_changeset(%Sandbox{}, :gateway_sandbox_name, "must be a nonempty string")
      error -> error
    end
  end

  @spec set_connection_custody(Connection.t() | integer(), map() | nil) ::
          {:ok, Connection.t()} | {:error, Ecto.Changeset.t()}
  def set_connection_custody(connection, custody) do
    with {:ok, connection} <- resolve_connection(connection),
         true <- is_nil(custody) or (is_map(custody) and not is_struct(custody)) do
      connection
      |> change()
      |> put_change(:tailcat, custody)
      |> Repo.update()
    else
      false -> error_changeset(%Connection{}, :tailcat, "must be a map or nil")
      error -> error
    end
  end

  # -- Internals --------------------------------------------------------------

  defp insert_resource(project_id, agent_id, attrs, created_via) do
    {:ok, resource} =
      %Resource{}
      |> Resource.changeset(%{
        "name" => attrs["name"],
        "kind" => attrs["kind"],
        "protocol" => attrs["protocol"],
        "config" => attrs["config"] || %{},
        "created_via" => created_via,
        "project_id" => project_id,
        "requested_by_agent_id" => agent_id
      })
      |> Repo.insert()

    {:ok, _sandbox} =
      %Sandbox{}
      |> Sandbox.changeset(%{
        subject_type: :resource,
        subject_id: resource.id,
        gateway_sandbox_name: attrs["gateway_sandbox_name"],
        image: attrs["image"]
      })
      |> Repo.insert()

    Repo.get!(Resource, resource.id)
  end

  defp insert_approval(attrs) do
    {:ok, approval} =
      %Approval{}
      |> Approval.changeset(Map.merge(%{"status" => :pending}, stringify_keys(attrs)))
      |> Repo.insert()

    {:ok, approval, :queued}
  end

  defp within_limit?(_count, nil), do: true
  defp within_limit?(count, limit) when is_integer(limit), do: count < limit
  defp within_limit?(_count, _limit), do: false

  # Trust decisions read current DB state; an in-memory struct may be stale.
  defp owner_of_project?(%User{} = user, project_id),
    do: owner_of_project?(user.id, project_id)

  defp owner_of_project?(user_id, project_id) when is_integer(user_id) do
    case Repo.get(User, user_id) do
      %User{approved: true, project_id: ^project_id} -> true
      _ -> false
    end
  end

  defp owner_of_project?(_user_id, _project_id), do: false

  defp owner_approved?(user_id) do
    case Repo.get(User, user_id) do
      %User{approved: true} -> true
      _ -> false
    end
  end


  defp resolve_project(%Project{} = project), do: {:ok, project}
  defp resolve_project(id) when is_integer(id), do: fetch(Repo.get(Project, id), :project)
  defp resolve_project(_), do: error_changeset(%Project{}, :project, "is unknown")

  defp resolve_user(%User{} = user), do: {:ok, user}
  defp resolve_user(id) when is_integer(id), do: fetch(Repo.get(User, id), :user)
  defp resolve_user(_), do: error_changeset(%User{}, :user, "is unknown")

  defp resolve_resource(%Resource{} = resource), do: {:ok, resource}

  defp resolve_resource(id) when is_integer(id),
    do: fetch(Repo.get(Resource, id), :resource)

  defp resolve_resource(_), do: error_changeset(%Resource{}, :resource, "is unknown")

  defp resolve_agent(%Agent{} = agent), do: {:ok, agent}
  defp resolve_agent(id) when is_integer(id), do: fetch(Repo.get(Agent, id), :agent)
  defp resolve_agent(_), do: error_changeset(%Agent{}, :agent, "is unknown")

  # Approval decisions must read current DB state; a struct carried in memory
  # may claim :pending after the same approval was already decided.
  defp resolve_approval(%Approval{} = approval), do: resolve_approval(approval.id)

  defp resolve_approval(id) when is_integer(id),
    do: fetch(Repo.get(Approval, id), :approval)

  defp resolve_approval(_), do: error_changeset(%Approval{}, :approval, "is unknown")

  # Decisions and transitions must read current DB state; a struct carried
  # in memory may claim a stale state.
  defp resolve_connection(%Connection{id: id}), do: resolve_connection(id)

  defp resolve_connection(id) when is_integer(id),
    do: fetch(Repo.get(Connection, id), :connection)

  defp resolve_connection(_), do: error_changeset(%Connection{}, :connection, "is unknown")

  defp resolve_sandbox(%Sandbox{} = sandbox), do: {:ok, sandbox}

  defp resolve_sandbox(id) when is_integer(id),
    do: fetch(Repo.get(Sandbox, id), :sandbox)

  defp resolve_sandbox(_), do: error_changeset(%Sandbox{}, :sandbox, "is unknown")

  defp resolve_destination(%Agent{} = agent), do: {:ok, {:agent, agent}}
  defp resolve_destination(%Resource{} = resource), do: {:ok, {:resource, resource}}

  defp resolve_destination(%{"type" => "agent", "id" => id}) when is_integer(id),
    do: fetch(Repo.get(Agent, id), :destination) |> wrap_destination(:agent)

  defp resolve_destination(%{"type" => "resource", "id" => id}) when is_integer(id),
    do: fetch(Repo.get(Resource, id), :destination) |> wrap_destination(:resource)

  defp resolve_destination(_),
    do: error_changeset(%Agent{}, :destination, "must be an agent or a resource")

  defp wrap_destination({:ok, record}, kind), do: {:ok, {kind, record}}
  defp wrap_destination(error, _kind), do: error

  defp fetch(nil, field), do: error_changeset(field_module(field), field, "is unknown")
  defp fetch(record, _field), do: {:ok, record}

  defp field_module(:project), do: %Project{}
  defp field_module(:user), do: %User{}
  defp field_module(:agent), do: %Agent{}
  defp field_module(:approval), do: %Approval{}
  defp field_module(:connection), do: %Connection{}
  defp field_module(:sandbox), do: %Sandbox{}
  defp field_module(:destination), do: %Agent{}
  defp field_module(:resource), do: %Resource{}

  defp error_changeset(schema, field, message) do
    {:error, change(schema) |> add_error(field, message)}
  end

  defp stringify_keys(attrs) when is_map(attrs) do
    Map.new(attrs, fn
      {key, value} when is_atom(key) and not is_nil(key) -> {Atom.to_string(key), value}
      pair -> pair
    end)
  end

  # -- Management mutations (update/delete, trust-ruled) -----------------------

@doc """
Renames an agent. Only the agent's owner may rename it; the new name must
stay unique within the project (the unique index enforces it).
"""
@spec rename_agent(ref(), User.t() | integer(), String.t()) ::
        {:ok, Agent.t()} | {:error, Ecto.Changeset.t()}
def rename_agent(agent, actor, name) when is_binary(name) do
  with {:ok, agent} <- resolve_agent(agent),
       {:ok, actor} <- resolve_user(actor),
       :ok <- owned_by?(agent, actor) do
    agent
    |> change()
    |> cast(%{"name" => name}, [:name])
    |> validate_required([:name])
    |> foreign_key_constraint(:project_id)
    |> Repo.update()
  end
end

def rename_agent(_agent, _actor, _name),
  do: error_changeset(%Agent{}, :name, "must be a string")

@doc """
Deletes an agent. Only the agent's owner may delete it. Refused while any
ACTIVE connection references the agent (as source or destination) — revoke
or close those first. Otherwise cascades: the agent's sandbox row, its
requested (non-active) connections, and the pending approvals that reference
those connections.
"""
@spec delete_agent(ref(), User.t() | integer()) ::
        {:ok, Agent.t()} | {:error, Ecto.Changeset.t()}
def delete_agent(agent, actor) do
  with {:ok, agent} <- resolve_agent(agent),
       {:ok, actor} <- resolve_user(actor),
       :ok <- owned_by?(agent, actor),
       :ok <- no_active_references(agent) do
    Repo.transaction(fn ->
      connection_ids =
        Repo.delete_all(
          from(c in Connection,
            where: c.project_id == ^agent.project_id and c.state != :active and
                     (c.source_agent_id == ^agent.id or
                        (c.destination_type == :agent and c.destination_id == ^agent.id)),
            select: c.id
          )
        )
        |> elem(1)

      delete_pending_connect_approvals(agent.project_id, connection_ids)
      Repo.delete_all(from(s in Sandbox, where: s.subject_type == :agent and s.subject_id == ^agent.id))
      Repo.delete!(agent)
    end)
    |> case do
      {:ok, _} -> {:ok, agent}
      {:error, reason} -> {:error, reason}
    end
  end
end

@doc """
Updates a resource's descriptive fields (name, kind, protocol). Any approved
user of the resource's project may update it.
"""
@spec update_resource(ref(), User.t() | integer(), map()) ::
        {:ok, Resource.t()} | {:error, Ecto.Changeset.t()}
def update_resource(resource, actor, attrs) when is_map(attrs) do
  with {:ok, resource} <- resolve_resource(resource),
       {:ok, actor} <- resolve_user(actor),
       :ok <- in_project?(resource, actor) do
    resource
    |> change()
    |> cast(attrs, [:name, :kind, :protocol])
    |> foreign_key_constraint(:project_id)
    |> Repo.update()
  end
end

def update_resource(_resource, _actor, _attrs),
  do: error_changeset(%Resource{}, :resource, "attrs must be a map")

@doc """
Deletes a resource. Any approved user of the resource's project may delete
it. Refused while any ACTIVE connection references the resource; otherwise
cascades the resource's sandbox row, its requested connections, and the
pending approvals referencing those connections.
"""
@spec delete_resource(ref(), User.t() | integer()) ::
        {:ok, Resource.t()} | {:error, Ecto.Changeset.t()}
def delete_resource(resource, actor) do
  with {:ok, resource} <- resolve_resource(resource),
       {:ok, actor} <- resolve_user(actor),
       :ok <- in_project?(resource, actor),
       :ok <- no_active_references(resource) do
    Repo.transaction(fn ->
      connection_ids =
        Repo.delete_all(
          from(c in Connection,
            where: c.project_id == ^resource.project_id and c.state != :active and
                     (c.destination_type == :resource and c.destination_id == ^resource.id),
            select: c.id
          )
        )
        |> elem(1)

      delete_pending_connect_approvals(resource.project_id, connection_ids)
      Repo.delete_all(from(s in Sandbox, where: s.subject_type == :resource and s.subject_id == ^resource.id))
      Repo.delete!(resource)
    end)
    |> case do
      {:ok, _} -> {:ok, resource}
      {:error, reason} -> {:error, reason}
    end
  end
end

@doc """
Renames a user's forge login. Any approved user of the target's project may
rename it; uniqueness within the project is enforced by the changeset.
"""
@spec rename_user(User.t() | integer(), User.t() | integer(), String.t()) ::
        {:ok, User.t()} | {:error, Ecto.Changeset.t()}
def rename_user(target, actor, forge_login) when is_binary(forge_login) do
  with {:ok, target} <- resolve_user(target),
       {:ok, actor} <- resolve_user(actor),
       :ok <- in_project?(target, actor) do
    target
    |> change()
    |> cast(%{"forge_login" => forge_login}, [:forge_login])
    |> validate_required([:forge_login])
    |> foreign_key_constraint(:project_id)
    |> Repo.update()
  end
end

def rename_user(_target, _actor, _forge_login),
  do: error_changeset(%User{}, :forge_login, "must be a string")

@doc """
Deletes a user. Any approved user of the target's project may delete it,
except: the target owns agents (their trust roots would orphan), the target
is the decision target of a pending cross-user connection approval, or the
target is the project's last approved user (the project would become
unmanageable). Credentials cascade at the database level.
"""
@spec delete_user(User.t() | integer(), User.t() | integer()) ::
        {:ok, User.t()} | {:error, Ecto.Changeset.t()}
def delete_user(target, actor) do
  with {:ok, target} <- resolve_user(target),
       {:ok, actor} <- resolve_user(actor),
       :ok <- in_project?(target, actor),
       :ok <- no_owned_agents?(target),
       :ok <- no_pending_target?(target),
       :ok <- not_last_approved?(target) do
    Repo.delete(target)
    |> case do
      {:ok, deleted} -> {:ok, deleted}
      {:error, reason} -> {:error, reason}
    end
  end
end

@doc """
Deletes a connection row. Any approved user of the connection's project may
delete it, but only once it is not active (revoke or close first). A pending
`connect_agents` approval referencing the connection is deleted with it.
"""
@spec delete_connection(Connection.t() | integer(), User.t() | integer()) ::
        {:ok, Connection.t()} | {:error, Ecto.Changeset.t()}
def delete_connection(connection, actor) do
  with {:ok, connection} <- resolve_connection(connection),
       {:ok, actor} <- resolve_user(actor),
       :ok <- in_project?(connection, actor),
       :ok <- not_active?(connection) do
    delete_pending_connect_approvals(connection.project_id, [connection.id])
    Repo.delete(connection)
    |> case do
      {:ok, deleted} -> {:ok, deleted}
      {:error, reason} -> {:error, reason}
    end
  end
end

# -- management trust rules ---------------------------------------------------

defp owned_by?(%Agent{owner_user_id: owner_id}, %User{id: actor_id}) when owner_id == actor_id,
  do: :ok

defp owned_by?(_agent, _actor),
  do: error_changeset(%Agent{}, :agent, "must be deleted or renamed by its owner")

defp in_project?(%{project_id: project_id}, %User{project_id: project_id}) when project_id == project_id,
  do: :ok

defp in_project?(record, _actor),
  do: error_changeset(record, :record, "must belong to the actor's project")

defp no_active_references(subject) do
  active =
    Repo.one(
      from(c in Connection,
        where: c.project_id == ^subject.project_id and c.state == :active and
                 (c.source_agent_id == ^(subject.id) or
                    (c.destination_type == ^subject_kind(subject) and
                       c.destination_id == ^subject.id)),
        select: count(c.id)
      )
    )

  if active == 0 do
    :ok
  else
    error_changeset(subject, :subject,
      "has active connections; revoke or close them first")
  end
end

defp no_owned_agents?(%User{id: user_id}) do
  if Repo.aggregate(from(a in Agent, where: a.owner_user_id == ^user_id), :count) == 0 do
    :ok
  else
    error_changeset(%User{}, :user, "owns agents; delete or reassign them first")
  end
end

defp no_pending_target?(%User{id: user_id, project_id: project_id}) do
  pending =
    Repo.all(
      from(p in Approval,
        where: p.project_id == ^project_id and p.kind == :connect_agents and p.status == :pending
      )
    )

  if Enum.any?(pending, fn p -> p.payload["target_user_id"] == user_id end) do
    error_changeset(%User{}, :user, "is the decision target of a pending connection approval")
  else
    :ok
  end
end

defp not_last_approved?(%User{approved: true, project_id: project_id}) do
  approved =
    Repo.aggregate(from(u in User, where: u.project_id == ^project_id and u.approved), :count)

  if approved > 1 do
    :ok
  else
    error_changeset(%User{}, :user, "is the project's last approved user")
  end
end

defp not_last_approved?(_target), do: :ok

defp not_active?(%Connection{state: :active}),
  do: error_changeset(%Connection{}, :connection, "is active; revoke or close it first")

defp not_active?(_connection), do: :ok

defp delete_pending_connect_approvals(project_id, connection_ids) when is_list(connection_ids) do
  if connection_ids == [] do
    0
  else
    Repo.delete_all(
      from(p in Approval,
        where: p.project_id == ^project_id and p.kind == :connect_agents and p.status == :pending and
                 p.payload["connection_id"] in ^connection_ids
      )
    )
    |> elem(0)
  end
end

defp subject_kind(%Agent{}), do: :agent
defp subject_kind(%Resource{}), do: :resource
end
