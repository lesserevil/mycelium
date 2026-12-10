# The HTTP adapter for the manage capability: thin by contract, so the
# tests pin the status-code mapping and the bearer forwarding only.
defmodule Mycelium.Service.ManageHTTPTest do
  use ExUnit.Case, async: true

  import Ecto.Adapters.SQL.Sandbox, only: [start_owner!: 2, stop_owner: 1]
  import Plug.Conn, only: [put_req_header: 3]

  alias Mycelium.Core
  alias Mycelium.Core.Repo
  alias Mycelium.Service.Endpoint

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
        "default_branch" => "main"
      })

    project
  end

  defp user!(project, login) do
    {:ok, user} = Core.add_user(project, %{"forge_login" => login})
    key = "key-#{login}-#{System.unique_integer([:positive])}"
    {:ok, _} = Core.add_credential(user, %{"kind" => :api_key, "material" => key})
    key
  end

  defp call(method, path, key, body \\ %{}) do
    conn =
      Plug.Test.conn(method, path, body)
      |> put_req_header("content-type", "application/json")
      |> then(fn conn ->
        if key, do: put_req_header(conn, "authorization", "Bearer #{key}"), else: conn
      end)

    conn
    |> Endpoint.call(Endpoint.init([]))
  end

  test "missing bearer is unauthorized" do
    assert 401 = call("get", "/mycelium/v1/manage/summary", nil).status
  end

  test "session resolves a key and refuses a bad one" do
    project = project!("http")
    key = user!(project, "http-user")

    conn = call("post", "/mycelium/v1/manage/session", nil, %{"secret" => key})
    assert conn.status == 200
    assert %{"user" => %{"forge_login" => "http-user"}} = Jason.decode!(conn.resp_body)

    assert 401 = call("post", "/mycelium/v1/manage/session", nil, %{"secret" => "nope"}).status
  end

  test "creates map to 201 and queues to 202; refusals map to 422" do
    project = project!("http-crud")
    key = user!(project, "crud-user")

    conn = call("post", "/mycelium/v1/manage/agents", key, %{"name" => "worker"})
    assert conn.status == 201

    assert 201 = call("post", "/mycelium/v1/manage/agents", key, %{"name" => "worker-2"}).status

    assert 422 = call("post", "/mycelium/v1/manage/agents", key, %{"name" => "  "}).status

    # Same-owner connection: created (201). Cross-owner: queued (202).
    agents =
      call("get", "/mycelium/v1/manage/agents", key)
      |> Map.get(:resp_body)
      |> Jason.decode!()
      |> get_in(["agents"])

    [first, second] = agents

    conn =
      call("post", "/mycelium/v1/manage/connections", key, %{
        "source_id" => first["id"],
        "destination" => %{"type" => "agent", "id" => second["id"]},
        "protocol" => "stdio"
      })

    assert conn.status == 201

    {:ok, owner2} = Core.add_user(project, %{"forge_login" => "other", "approved_by_user_id" => Enum.find(Repo.all(Mycelium.Core.User), &(&1.forge_login == "crud-user")).id})
    {:ok, foreign_agent} = Core.add_agent(project, owner2, %{"name" => "foreign"})

    conn =
      call("post", "/mycelium/v1/manage/connections", key, %{
        "source_id" => first["id"],
        "destination" => %{"type" => "agent", "id" => foreign_agent.id},
        "protocol" => "stdio"
      })

    assert conn.status == 202
    assert %{"outcome" => "queued"} = Jason.decode!(conn.resp_body)
  end

  test "unknown and foreign targets are 404" do
    project = project!("http-404")
    key = user!(project, "lost-user")

    assert 404 =
             call("post", "/mycelium/v1/manage/connections", key, %{
               "source_id" => 999_999,
               "destination" => %{"type" => "agent", "id" => 999_999},
               "protocol" => "x"
             }).status

    assert 404 =
             call("post", "/mycelium/v1/manage/connections/999999/state", key, %{
               "state" => "revoked"
             }).status
  end

  test "a path-param id (decimal string) decides an approval over HTTP" do
    project = project!("http-decide")
    {:ok, owner1} = Core.add_user(project, %{"forge_login" => "owner-1"})
    key1 = user_credential!(owner1)
    {:ok, owner2} = Core.add_user(project, %{"forge_login" => "owner-2", "approved_by_user_id" => owner1.id})
    key2 = user_credential!(owner2)
    {:ok, agent_a} = Core.add_agent(project, owner1, %{"name" => "a1"})
    {:ok, agent_b} = Core.add_agent(project, owner2, %{"name" => "b1"})

    conn =
      call("post", "/mycelium/v1/manage/connections", key1, %{
        "source_id" => agent_a.id,
        "destination" => %{"type" => "agent", "id" => agent_b.id},
        "protocol" => "stdio"
      })

    assert conn.status == 202
    assert %{"approval_id" => approval_id, "outcome" => "queued"} = Jason.decode!(conn.resp_body)

    # The id arrives from the path as a string; the destination owner decides.
    conn = call("post", "/mycelium/v1/manage/approvals/#{approval_id}/decide", key2, %{"decision" => "approve"})
    assert conn.status == 200
    assert %{"ok" => true} = Jason.decode!(conn.resp_body)
  end

  defp user_credential!(user) do
    key = "key-#{user.forge_login}-#{System.unique_integer([:positive])}"
    {:ok, _} = Core.add_credential(user, %{"kind" => :api_key, "material" => key})
    key
  end
end
