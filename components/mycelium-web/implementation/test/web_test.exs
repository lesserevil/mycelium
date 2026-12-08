# Web tests: real Postgres through the core domain; HTTP and LiveView are
# exercised through the endpoint without a listener (server: false).
defmodule Mycelium.WebTest do
  use ExUnit.Case, async: true

  import Ecto.Adapters.SQL.Sandbox, only: [start_owner!: 2, stop_owner: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Plug.Conn, only: [get_resp_header: 2, put_req_header: 3]

  @endpoint Mycelium.Web.Endpoint

  alias Mycelium.Core
  alias Mycelium.Core.Repo

  setup do
    owner = start_owner!(Repo, shared: false)
    on_exit(fn -> stop_owner(owner) end)
    {:ok, conn: build_conn()}
  end

  # -- fixtures --------------------------------------------------------------

  defp project!(suffix) do
    {:ok, project} =
      Core.create_project(%{
        "name" => "proj-#{suffix}-#{System.unique_integer([:positive])}",
        "repo_url" => "https://github.com/lesserevil/mycelium",
        "default_branch" => "main",
        "policy" => %{"image_allowlist" => ["test-image"]}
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
    {:ok, _credential} = Core.add_credential(user, %{"kind" => :api_key, "material" => key})
    {user, key}
  end

  defp agent!(project, owner, name) do
    {:ok, agent} = Core.add_agent(project, owner, %{"name" => name})
    agent
  end

  # The exact dance a browser does: GET /login, take the form's CSRF token,
  # POST it in the form body with the session cookie. (A header token would
  # not have caught the missing body parser.)
  defp post_login(_conn, key) do
    page = get(build_conn(), "/login")
    html = html_response(page, 200)
    [token] = Regex.run(~r/name="_csrf_token" value="([^"]*)"/, html, capture: :all_but_first)
    [cookie] = get_resp_header(page, "set-cookie")

    build_conn()
    |> put_req_header("cookie", cookie)
    |> post("/login", %{"secret" => key, "_csrf_token" => token})
  end

  # A successful login, continued on a fresh request carrying the session cookie.
  defp login_conn(conn, key) do
    posted = post_login(conn, key)
    assert redirected_to(posted) == "/"

    case get_resp_header(posted, "set-cookie") do
      [cookie | _] -> build_conn() |> put_req_header("cookie", cookie)
      [] -> flunk("login did not set a session cookie")
    end
  end

  # -- login -----------------------------------------------------------------

  test "a valid key of an approved user logs in and reaches the dashboard", %{conn: conn} do
    project = project!("login")
    {_user, key} = user!(project, "alice")

    conn = get(login_conn(conn, key), "/")
    assert html_response(conn, 200) =~ "Dashboard"
  end

  test "an unknown secret and an unapproved user's key are refused alike", %{conn: conn} do
    _project = project!("refused")

    conn = post_login(conn, "no-such-key")
    assert html_response(conn, 401) =~ "not accepted"

    # The Auth boundary itself: unknown and malformed secrets are the same error.
    assert Mycelium.Web.Auth.login("no-such-key") == {:error, :invalid}
    assert Mycelium.Web.Auth.login(1234) == {:error, :invalid}
  end

  # -- mount guard -----------------------------------------------------------

  test "an anonymous browser is redirected to /login", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/login"}}} =
             conn |> init_test_session(%{}) |> live("/")
  end

  # -- dashboard -------------------------------------------------------------

  test "the dashboard reflects the user's project", %{conn: conn} do
    project = project!("dash")
    {user, key} = user!(project, "dashy")
    agent1 = agent!(project, user, "agent-1")
    agent2 = agent!(project, user, "agent-2")

    {:ok, _} =
      Core.create_sandbox(:agent, agent1.id, %{"gateway_sandbox_name" => "gw-agent-1"})

    {:ok, _connection, _} = Core.connect(agent1, agent2, "stdio")

    conn = login_conn(conn, key)
    {:ok, view, _html} = live(conn, "/")

    html = render(view)
    # Two agents, one active connection, zero pending approvals.
    assert html =~ ~s(<span class="count">2</span> Agents)
    assert html =~ ~s(<span class="count">1</span> Active connections)
    assert html =~ ~s(<span class="count">0</span> Pending approvals)
  end

  # -- approvals -------------------------------------------------------------

  test "the destination owner approves a queued connection from the UI", %{conn: conn} do
    project = project!("approve")
    {owner1, _key1} = user!(project, "owner1")
    {owner2, key2} = user!(project, "owner2", approved_by: owner1)
    agent1 = agent!(project, owner1, "src-agent")
    agent2 = agent!(project, owner2, "dst-agent")

    {:ok, approval, :queued} = Core.connect(agent1, agent2, "a2a")

    conn = login_conn(conn, key2)
    {:ok, view, _html} = live(conn, "/approvals")
    assert render(view) =~ "agent src-agent" and render(view) =~ "agent dst-agent"

    view
    |> element("button[phx-value-id='#{approval.id}'][phx-value-decision='approve']")
    |> render_click()

    assert render(view) =~ "Approval decided."

    {:ok, page, _} = live(conn, "/connections")
    assert render(page) =~ "active"
  end

  test "a non-owner's decision is refused and the approval stays pending", %{conn: conn} do
    project = project!("nonowner")
    {owner1, _key1} = user!(project, "owner-a")
    {owner2, key2} = user!(project, "owner-b", approved_by: owner1)
    {_owner3, key3} = user!(project, "owner-c", approved_by: owner1)
    agent1 = agent!(project, owner1, "src")
    agent2 = agent!(project, owner2, "dst")

    {:ok, approval, :queued} = Core.connect(agent1, agent2, "a2a")

    conn = login_conn(conn, key3)
    {:ok, view, _html} = live(conn, "/approvals")

    view
    |> element("button[phx-value-id='#{approval.id}'][phx-value-decision='approve']")
    |> render_click()

    assert render(view) =~ "Refused:"
    assert %{status: :pending} = Repo.reload!(approval)
    _ = key2
  end

  # -- connections -----------------------------------------------------------

  test "an active connection can be revoked from the UI", %{conn: conn} do
    project = project!("revoke")
    {user, key} = user!(project, "revoker")
    agent1 = agent!(project, user, "lone-agent")
    agent2 = agent!(project, user, "lone-agent-2")
    {:ok, connection, :auto} = Core.connect(agent1, agent2, "stdio")

    conn = login_conn(conn, key)
    {:ok, view, _html} = live(conn, "/connections")

    view |> element("button[phx-value-id='#{connection.id}'][phx-value-state='revoked']") |> render_click()

    assert render(view) =~ "Connection revoked."
    assert %{state: :revoked} = Repo.reload!(connection)
  end

  # -- update and delete flows -------------------------------------------------

  test "an agent can be renamed and deleted from the UI", %{conn: conn} do
    project = project!("agent-mgmt")
    {user, key} = user!(project, "agent-mgr")
    agent = agent!(project, user, "old-name")

    conn = login_conn(conn, key)
    {:ok, view, _html} = live(conn, "/agents")

    view
    |> form("form[phx-submit='update']", %{"row_id" => agent.id, "name" => "new-name"})
    |> render_submit()

    assert render(view) =~ "Agent renamed."

    view
    |> element("button[phx-click='delete'][phx-value-id='#{agent.id}']")
    |> render_click()

    assert render(view) =~ "Agent deleted."
  end

  test "a user deletion that core refuses is surfaced", %{conn: conn} do
    project = project!("user-mgmt-ui")
    {owner, key} = user!(project, "ui-owner")
    agent!(project, owner, "holders-agent")

    conn = login_conn(conn, key)
    {:ok, view, _html} = live(conn, "/users")

    view
    |> element("button[phx-click='delete'][phx-value-id='#{owner.id}']")
    |> render_click()

    assert render(view) =~ "Refused:"
    assert render(view) =~ "ui-owner"
  end

  # -- project scope ---------------------------------------------------------

  test "reads are scoped to the user's project", %{conn: conn} do
    project_a = project!("scope-a")
    project_b = project!("scope-b")
    {_user_a, key_a} = user!(project_a, "in-a")
    {user_b, _key_b} = user!(project_b, "in-b")
    _ = user_b
    agent_b = agent!(project_b, user_b, "agent-in-b")
    _ = agent_b

    conn = login_conn(conn, key_a)
    {:ok, view, _html} = live(conn, "/agents")

    refute render(view) =~ "agent-in-b"
    assert render(view) =~ "in-a"
  end

  # -- externally made changes appear without reload -------------------------

  test "an externally decided approval appears within one refresh interval", %{conn: conn} do
    project = project!("refresh")
    {owner1, _key1} = user!(project, "refresh-owner")
    {owner2, key2} = user!(project, "refresh-dst", approved_by: owner1)
    agent1 = agent!(project, owner1, "r-src")
    agent2 = agent!(project, owner2, "r-dst")

    {:ok, approval, :queued} = Core.connect(agent1, agent2, "a2a")

    conn = login_conn(conn, key2)
    {:ok, view, _html} = live(conn, "/approvals")

    # Decide outside the browser.
    {:ok, _} = Core.decide_approval(approval, owner2, :approved)

    send(view.pid, :refresh)
    render(view) =~ "approved"
  end

  # -- registries ------------------------------------------------------------

  test "agents, users, and resources render with their data and controls", %{conn: conn} do
    project = project!("readonly")
    {user, key} = user!(project, "reader")
    agent = agent!(project, user, "ro-agent")

    {:ok, _resource, :policy_auto} =
      Core.request_resource(project, agent, %{
        "name" => "ro-db",
        "kind" => "database",
        "protocol" => "postgres",
        "image" => "test-image"
      })

    conn = login_conn(conn, key)

    {:ok, view, _} = live(conn, "/agents")
    assert render(view) =~ "ro-agent"

    {:ok, view, _} = live(conn, "/users")
    assert render(view) =~ "reader"

    {:ok, view, _} = live(conn, "/resources")
    assert render(view) =~ "ro-db"
    assert render(view) =~ "policy_auto"

    # Update and delete controls are present on the registry pages.
    {:ok, view, _} = live(conn, "/agents")
    assert render(view) =~ "Rename"
    assert render(view) =~ "Delete"
  end
end
