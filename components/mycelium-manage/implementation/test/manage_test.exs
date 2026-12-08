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
    {owner2, key2} = user!(project, "owner-2", approved_by: owner1)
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
    agent = agent!(project, user, "invalid-agent")

    assert {:error, %{code: :refused}} = Manage.call(key, "agents.create", %{"name" => "  "})
    assert {:error, %{code: :refused}} = Manage.call(key, "users.create", %{})

    assert {:error, %{code: :invalid}} = Manage.call(key, "agents.create", "not a map")
  end
end
