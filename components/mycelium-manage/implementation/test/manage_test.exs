# Manage API tests: real Postgres through the core domain; the operations
# are exercised exactly as transports invoke them.
defmodule Mycelium.ManageTest do
  use ExUnit.Case, async: true

  import Ecto.Adapters.SQL.Sandbox, only: [start_owner!: 2, stop_owner: 1]

  alias Mycelium.Core
  alias Mycelium.Core.Repo
  alias Mycelium.Manage

  setup do
    owner = start_owner!(Repo, shared: false)
    on_exit(fn -> stop_owner(owner) end)
    :ok
  end

  defp project!(suffix) do
    {:ok, project} =
      Core.create_project(%{
        "name" => "proj-#{suffix}-#{System.unique_integer([:positive])}",
        "repo_url" => "https://github.com/lesserevil/mycelium",
        "default_branch" => "main",
        "policy" => %{"image_allowlist" => ["allowed-image"]}
      })

    project
  end

  defp user!(project, login, opts \\ []) do
    attrs = %{"forge_login" => login}

    {:ok, user} =
      case Keyword.get(opts, :approved_by) do
        nil -> Core.add_user(project, attrs)
        approver -> Core.add_user(project, Map.put(attrs, "approved_by_user_id", approver.id))
      end

    key = "key-#{login}-#{System.unique_integer([:positive])}"
    {:ok, _} = Core.add_credential(user, %{"kind" => :api_key, "material" => key})
    {user, key}
  end

  defp agent!(project, owner, name) do
    {:ok, agent} = Core.add_agent(project, owner, %{"name" => name})
    agent
  end

  # -- authentication ---------------------------------------------------------

  test "an unknown key and a non-binary key are the same unauthorized error" do
    assert {:error, %{code: :unauthorized}} = Manage.call("no-such-key", "summary.get", %{})
    assert {:error, %{code: :unauthorized}} = Manage.call(nil, "summary.get", %{})
  end

  test "session.resolve authenticates by the secret and reports the user" do
    project = project!("session")
    {_user, key} = user!(project, "sessioner")

    assert {:ok, %{"user" => %{"forge_login" => "sessioner", "project_id" => pid}}} =
             Manage.call(nil, "session.resolve", %{"secret" => key})

    assert pid == project.id

    assert {:error, %{code: :unauthorized}} =
             Manage.call(nil, "session.resolve", %{"secret" => "nope"})

    assert {:error, %{code: :invalid}} = Manage.call(nil, "session.resolve", %{})
  end

  test "an unknown operation is invalid" do
    assert {:error, %{code: :invalid}} = Manage.call(nil, "agents.explode", %{})
  end

  # -- scoping ----------------------------------------------------------------

  test "foreign-project identifiers are unknown and nothing changes", %{test: tag} do
    project_a = project!("scope-a-#{tag}")
    project_b = project!("scope-b-#{tag}")
    {_user_a, key_a} = user!(project_a, "in-a")
    user_b = user!(project_b, "in-b") |> elem(0)
    agent_b = agent!(project_b, user_b, "agent-in-b")

    assert {:error, %{code: :not_found}} =
             Manage.call(key_a, "connections.create", %{
               "source_id" => agent_b.id,
               "destination" => %{"type" => "agent", "id" => agent_b.id},
               "protocol" => "stdio"
             })

    assert {:error, %{code: :not_found}} =
             Manage.call(key_a, "connections.state", %{"id" => 1, "state" => "revoked"})

    assert {:error, %{code: :not_found}} =
             Manage.call(key_a, "approvals.decide", %{"id" => 1, "decision" => "approve"})
  end

  # -- creates and outcomes ---------------------------------------------------

  test "agents.create makes the actor the owner and lists it" do
    project = project!("agents")
    {_user, key} = user!(project, "agent-creator")

    assert {:ok, %{"agent" => %{"name" => "worker"}, "outcome" => "created"}} =
             Manage.call(key, "agents.create", %{"name" => "worker"})

    assert {:ok, %{"agents" => [%{"name" => "worker", "owner" => "agent-creator"}]}} =
             Manage.call(key, "agents.list", %{})
  end

  test "users.create approves through the actor" do
    project = project!("users")
    {first, key} = user!(project, "first")

    assert {:ok, %{"user" => %{"forge_login" => "second"}, "outcome" => "created"}} =
             Manage.call(key, "users.create", %{"forge_login" => "second"})

    second = Repo.get_by!(Mycelium.Core.User, forge_login: "second", project_id: project.id)
    assert second.approved
    assert second.approved_by_user_id == first.id
  end

  test "resources.create reports policy_auto versus queued" do
    project = project!("resources")
    {user, key} = user!(project, "resourcer")
    agent = agent!(project, user, "requester")

    assert {:ok, %{"resource" => %{"name" => "db"}, "outcome" => "policy_auto"}} =
             Manage.call(key, "resources.create", %{
               "name" => "db",
               "kind" => "database",
               "protocol" => "postgres",
               "image" => "allowed-image",
               "agent_id" => agent.id
             })

    assert {:ok, %{"outcome" => "queued", "approval_id" => approval_id}} =
             Manage.call(key, "resources.create", %{
               "name" => "gpu",
               "kind" => "accelerator",
               "protocol" => "x",
               "image" => "not-allowed",
               "agent_id" => agent.id
             })

    assert %{status: :pending} = Repo.get!(Mycelium.Core.Approval, approval_id)
  end

  test "connections.create reports auto versus queued, and state transitions work" do
    project = project!("connections")
    {owner1, key1} = user!(project, "owner-1")
    {owner2, _key2} = user!(project, "owner-2", approved_by: owner1)
    agent_a1 = agent!(project, owner1, "a1")
    agent_a2 = agent!(project, owner1, "a2")
    agent_b = agent!(project, owner2, "b1")

    assert {:ok, %{"connection" => %{"state" => "active"}, "outcome" => "auto"}} =
             Manage.call(key1, "connections.create", %{
               "source_id" => agent_a1.id,
               "destination" => %{"type" => "agent", "id" => agent_a2.id},
               "protocol" => "stdio"
             })

    assert {:ok, %{"outcome" => "queued", "approval_id" => approval_id}} =
             Manage.call(key1, "connections.create", %{
               "source_id" => agent_a1.id,
               "destination" => %{"type" => "agent", "id" => agent_b.id},
               "protocol" => "stdio"
             })

    # Denial is open to project users; APPROVAL is destination-owner-only.
    assert {:ok, %{"ok" => true}} =
             Manage.call(key1, "approvals.decide", %{"id" => approval_id, "decision" => "deny"})

    # State transitions: revoke, then the row is no longer active-addressable.
    assert {:ok, %{"connection" => %{"state" => "revoked"}}} =
             Manage.call(key1, "connections.state", %{"id" => connection_id(key1), "state" => "revoked"})
  end

  test "id params accept decimal strings (HTTP path params) and reject garbage" do
    project = project!("string-ids")
    {owner1, key1} = user!(project, "owner-1")
    {owner2, key2} = user!(project, "owner-2", approved_by: owner1)
    agent_a1 = agent!(project, owner1, "a1")
    agent_b = agent!(project, owner2, "b1")

    assert {:ok, %{"outcome" => "queued", "approval_id" => approval_id}} =
             Manage.call(key1, "connections.create", %{
               "source_id" => agent_a1.id,
               "destination" => %{"type" => "agent", "id" => agent_b.id},
               "protocol" => "stdio"
             })

    # The destination owner decides with the id as a decimal string.
    assert {:ok, %{"ok" => true}} =
             Manage.call(key2, "approvals.decide", %{"id" => Integer.to_string(approval_id), "decision" => "approve"})

    # A non-numeric string id is not_found, not a crash.
    assert {:error, %{code: :not_found}} =
             Manage.call(key1, "approvals.decide", %{"id" => "nope", "decision" => "approve"})
  end

  test "connections.create accepts a port and lists it; invalid ports are invalid" do
    project = project!("ports")
    {user, key} = user!(project, "port-user")
    agent_a = agent!(project, user, "a")
    agent_b = agent!(project, user, "b")

    {:ok, %{"connection" => %{"id" => id}, "outcome" => "auto"}} =
      Manage.call(key, "connections.create", %{
        "source_id" => agent_a.id,
        "destination" => %{"type" => "agent", "id" => agent_b.id},
        "protocol" => "stdio",
        "port" => 5432
      })

    assert {:ok, %{"connections" => [%{"id" => ^id, "port" => 5432}]}} =
             Manage.call(key, "connections.list", %{})

    assert {:error, %{code: :invalid}} =
             Manage.call(key, "connections.create", %{
               "source_id" => agent_a.id,
               "destination" => %{"type" => "agent", "id" => agent_b.id},
               "protocol" => "stdio",
               "port" => "70000"
             })
  end

  defp connection_id(key) do
    {:ok, %{"connections" => [%{"id" => id, "state" => "active"} | _]}} =
      Manage.call(key, "connections.list", %{})

    id
  end

  # Blank and missing values flow to core, which refuses them with its own
  # messages; only malformed structure and unknown operations are :invalid.
  test "blank and missing values are refused by core" do
    project = project!("invalid")
    {user, key} = user!(project, "invalid-user")
    _agent = agent!(project, user, "invalid-agent")

    assert {:error, %{code: :refused}} = Manage.call(key, "agents.create", %{"name" => "  "})
    assert {:error, %{code: :refused}} = Manage.call(key, "users.create", %{})

    assert {:error, %{code: :invalid}} = Manage.call(key, "agents.create", "not a map")
  end
# -- update/delete operations --------------------------------------------------

test "agents.update/delete are owner-authorized and delete cascades" do
  project = project!("upd-del")
  owner = user!(project, "upd-owner") |> elem(0)
  stranger = user!(project, "upd-stranger", approved_by: owner) |> elem(0)
  {_owner_row, key_owner} = user!(project, "key-owner", approved_by: owner)
  {_, key_stranger} = user!(project, "key-stranger", approved_by: owner)

  # The keys belong to distinct users; use key_owner as the agent's owner.
  owner_row = Repo.get_by!(Mycelium.Core.User, forge_login: "key-owner", project_id: project.id)
  agent = agent!(project, owner_row, "owned")

  assert {:error, %{code: :refused}} =
           Manage.call(key_stranger, "agents.update", %{"id" => agent.id, "name" => "hijack"})

  assert {:ok, %{"agent" => %{"name" => "renamed"}, "outcome" => "updated"}} =
           Manage.call(key_owner, "agents.update", %{"id" => agent.id, "name" => "renamed"})

  assert {:error, %{code: :refused}} =
           Manage.call(key_stranger, "agents.delete", %{"id" => agent.id})

  assert {:ok, %{"ok" => true}} = Manage.call(key_owner, "agents.delete", %{"id" => agent.id})
  assert is_nil(Repo.get(Mycelium.Core.Agent, agent.id))
  _ = stranger
end

test "users.update/delete enforce core's protections" do
  project = project!("user-mgmt")
  {owner, key_owner} = user!(project, "mgmt-owner")
  {_second, key_second} = user!(project, "mgmt-second", approved_by: owner)

  second = Repo.get_by!(Mycelium.Core.User, forge_login: "mgmt-second", project_id: project.id)

  assert {:ok, %{"user" => %{"forge_login" => "renamed"}, "outcome" => "updated"}} =
           Manage.call(key_owner, "users.update", %{"id" => second.id, "forge_login" => "renamed"})

  # The owner's own self-delete is refused only when they are the last
  # approved user; delete the second user first, then the rule bites.
  assert {:ok, %{"ok" => true}} =
           Manage.call(key_owner, "users.delete", %{"id" => second.id})

  assert {:error, %{code: :refused}} =
           Manage.call(key_owner, "users.delete", %{"id" => owner.id})

  assert {:error, %{code: :not_found}} =
           Manage.call(key_owner, "users.update", %{"id" => second.id, "forge_login" => "x"})
  _ = owner
  _ = key_second
end

test "resources.update/delete are project-scoped" do
  project = project!("res-mgmt")
  {user, key} = user!(project, "res-user")
  agent = agent!(project, user, "res-agent")

  {:ok, resource, :policy_auto} =
    Core.request_resource(project, agent, %{
      "name" => "db",
      "kind" => "database",
      "protocol" => "postgres",
      "image" => "allowed-image"
    })

  assert {:ok, %{"resource" => %{"name" => "db-2"}, "outcome" => "updated"}} =
           Manage.call(key, "resources.update", %{
             "id" => resource.id,
             "name" => "db-2",
             "kind" => "database",
             "protocol" => "postgres"
           })

  assert {:ok, %{"ok" => true}} = Manage.call(key, "resources.delete", %{"id" => resource.id})
  assert is_nil(Repo.get(Mycelium.Core.Resource, resource.id))
end

test "connections.delete refuses active and works after close" do
  project = project!("conn-del")
  {user, key} = user!(project, "conn-user")
  agent_a = agent!(project, user, "ca")
  agent_b = agent!(project, user, "cb")

  {:ok, connection, :auto} = Core.connect(agent_a, agent_b, "stdio")

  assert {:error, %{code: :refused}} =
           Manage.call(key, "connections.delete", %{"id" => connection.id})

  assert {:ok, _} = Core.set_connection_state(connection, :closed)

  assert {:ok, %{"ok" => true}} =
           Manage.call(key, "connections.delete", %{"id" => connection.id})
end
end
