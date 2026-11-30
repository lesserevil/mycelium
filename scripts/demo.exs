# Live walkthrough driver (invoked by `make walkthrough` from the service
# implementation): boots inside the running app — Repo, gateway client, and
# the HTTP endpoint are already supervised — then provisions one agent
# sandbox and one resource sandbox on the real gateway, creates a connection,
# and stays up so you can poll the agent's desired state.
alias Mycelium.Core
alias Mycelium.Core.Repo

name = "demo-#{System.unique_integer([:positive])}"

{:ok, project} =
  Core.create_project(%{
    "name" => name,
    "repo_url" => "https://github.com/lesserevil/mycelium",
    "default_branch" => "main",
    "policy" => %{"image_allowlist" => ["mycelium/agent-base:0.1"]}
  })

{:ok, user} = Core.add_user(project, %{"forge_login" => "shedwards"})
{:ok, agent} = Core.add_agent(project, user, %{"name" => "main"})

{:ok, resource, _} =
  Core.request_resource(project, agent, %{
    "name" => "demo-db",
    "kind" => "database",
    "protocol" => "postgres",
    "image" => "mycelium/agent-base:0.1"
  })

resource_sandbox =
  Repo.get_by!(Mycelium.Core.Sandbox, subject_type: :resource, subject_id: resource.id)

{:ok, agent_sandbox} = Core.create_sandbox(:agent, agent.id, %{"image" => "mycelium/agent-base:0.1"})
{:ok, connection, _} = Core.connect(agent, resource, "postgres")

tls = Path.expand("~/.local/state/openshell/tls")

{:ok, client} =
  Openshell.Client.connect(
    [
      # shortcut: gateway address is install-specific (17670 here, docs use
      # 18080); MYCELIUM_GATEWAY_ADDRESS overrides for other boxes.
      address: System.get_env("MYCELIUM_GATEWAY_ADDRESS") || "127.0.0.1:17670",
      ca: System.get_env("OSX_CA") || Path.join(tls, "ca.crt"),
      cert: System.get_env("OSX_CERT") || Path.join(tls, "client/tls.crt"),
      key: System.get_env("OSX_KEY") || Path.join(tls, "client/tls.key")
    ],
    30_000
  )

{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, resource_sandbox)
{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, agent_sandbox)

IO.puts("DEMO project=#{name} connection=#{connection.id}")
IO.puts("DEMO within a few seconds the resource's supervisor checks in a tailcat address;")
IO.puts("DEMO verify the agent's desired state:")
IO.puts(
  "DEMO   curl -sS -X POST -H 'Content-Type: application/json' " <>
    "-d '{\"sandbox\":\"mycelium-agent-#{agent.id}\"}' http://127.0.0.1:4000/mycelium/v1/poll"
)
