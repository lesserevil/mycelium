# Live port-tunnel driver (CONN-001 evidence): boots inside the running app,
# provisions one agent sandbox (base image) and one postgres resource sandbox
# (pg-demo image) on the real gateway, creates a connection carrying port
# 5432, and stays up so the handshake and the tunnel can be verified:
#
#   curl -sS -X POST -H 'Content-Type: application/json' \
#     -d '{"sandbox":"mycelium-a-<agent_id>"}' http://127.0.0.1:4000/mycelium/v1/poll
#     # expect {"assignments":[{"address":"tc…","connection":<id>,"port":5432,"role":"dial"}]}
#
#   openshell sandbox exec mycelium-a-<agent_id> -- bash -c '<postgres packet probe>'
alias Mycelium.Core
alias Mycelium.Core.Repo

name = "demo-port-#{System.unique_integer([:positive])}"

{:ok, project} =
  Core.create_project(%{
    "name" => name,
    "repo_url" => "https://github.com/lesserevil/mycelium",
    "default_branch" => "main",
    "policy" => %{
      "resource_count_limit" => 1,
      "image_allowlist" => ["mycelium/agent-base:0.1", "mycelium/pg-demo:0.1"]
    }
  })

{:ok, user} = Core.add_user(project, %{"forge_login" => "shedwards"})
{:ok, agent} = Core.add_agent(project, user, %{"name" => "main"})

{:ok, resource, _} =
  Core.request_resource(project, agent, %{
    "name" => "demo-pg",
    "kind" => "database",
    "protocol" => "postgres",
    "image" => "mycelium/pg-demo:0.1"
  })

resource_sandbox =
  Repo.get_by!(Mycelium.Core.Sandbox, subject_type: :resource, subject_id: resource.id)

{:ok, agent_sandbox} = Core.create_sandbox(:agent, agent.id, %{"image" => "mycelium/agent-base:0.1"})

{:ok, connection, _} = Core.connect(agent, resource, "postgres", 5432)

tls = Path.expand("~/.local/state/openshell/tls")

{:ok, client} =
  Openshell.Client.connect(
    [
      address: System.get_env("MYCELIUM_GATEWAY_ADDRESS") || "127.0.0.1:17670",
      ca: System.get_env("OSX_CA") || Path.join(tls, "ca.crt"),
      cert: System.get_env("OSX_CERT") || Path.join(tls, "client/tls.crt"),
      key: System.get_env("OSX_KEY") || Path.join(tls, "client/tls.key")
    ],
    30_000
  )

{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, resource_sandbox)
{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, agent_sandbox)

IO.puts("DEMO project=#{name} connection=#{connection.id} port=#{connection.port}")
IO.puts("DEMO agent sandbox: mycelium-a-#{agent.id}   resource sandbox: mycelium-r-#{resource.id}")
IO.puts("DEMO poll the agent's desired state, then exec a postgres packet probe")
IO.puts(
  "DEMO   curl -sS -X POST -H 'Content-Type: application/json' " <>
    "-d '{\"sandbox\":\"mycelium-a-#{agent.id}\"}' http://127.0.0.1:4000/mycelium/v1/poll"
)
