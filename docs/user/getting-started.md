# Getting started

[Project guide](../README.md) → getting started

Mycelium is a project-level, multi-user sandbox manager for AI agents: it
provisions NVIDIA OpenShell sandboxes for agents and resources, connects them
over tailcat interconnects, and centrally manages sandbox configuration and
trust. This page gets the service running, tests passing, and one live
agent↔resource handshake proven on a real gateway.

## Fast path

```console
make quickstart
```

runs every setup step — prerequisite check, databases, migrations, the sandbox
image, and the full test suite — and prints what to run next: `make service`
to keep the service up, or `make walkthrough` to prove one live connection
(boots its own service, self-verifies, and stays up). Agents: use
[the agent quick-start](agent-quickstart.md) instead — same steps, with
expected outputs and a failure playbook. The rest of this page explains each
step in detail.

## Prerequisites

- **Elixir 1.18+ / OTP 27**
- **PostgreSQL** (dev/test)
- **Docker** — the compute driver behind your local OpenShell gateway must be
  able to see images you build with it
- **NVIDIA OpenShell 0.1.10** with a running local gateway: `openshell status`
  must report healthy, with mTLS client credentials under
  `~/.local/state/openshell/tls/`
- **tailcat v0.8.0** is pulled automatically by the sandbox image build
- Contributors: the [Literate AI](https://github.com/jordanhubbard/literate-ai)
  CLI (`litai`)

On a fresh box, the
[agent quickstart](agent-quickstart.md) installs all of these (including the
OpenShell gateway) with verbatim commands.

## Set up the databases

The domain lives in Postgres. Dev uses `mycelium_dev`, component tests use
`mycelium_core_test`:

```sql
CREATE USER mycelium WITH PASSWORD 'mycelium';
CREATE DATABASE mycelium_dev OWNER mycelium;
CREATE DATABASE mycelium_core_test OWNER mycelium;
```

Connection settings live in each component's `config/dev.exs` and
`config/test.exs`.

## Or: one command

`make quickstart` at the repository root does all of the above (databases,
dependencies, migrations, the sandbox image, and the full test suite)
idempotently; `make walkthrough` runs the live walkthrough below and
`make stop` stops the service. If you are an agent, follow
[docs/user/agent-quickstart.md](agent-quickstart.md) instead — same steps,
verbatim, with expected outputs.

## Run the tests

From the repository root:

```console
cd components/openshell-elixir/implementation     && mix deps.get && mix test   # hermetic (fake gateway)
cd components/mycelium-core/implementation         && mix deps.get && mix test   # real Postgres
cd components/mycelium-orchestration/implementation && mix deps.get && mix test   # real Postgres + fake gateway
cd components/mycelium-service/implementation      && mix deps.get && mix test   # real Postgres + Plug.Test
```

## Run the service

The service component is the running Mycelium: it supervises the domain's Repo,
the gateway client, and the HTTP endpoint.

```console
cd components/mycelium-service/implementation
mix deps.get
mix run -e 'Ecto.Migrator.run(Mycelium.Core.Repo, Application.app_dir(:mycelium_core, "priv/repo/migrations"), :up, all: true)'   # migrate (no auto-migrate yet)
mix run --no-halt                                                                                                                   # endpoint on :4000
```

Key configuration (`config/dev.exs`):

| Setting | Meaning |
| --- | --- |
| `:mycelium_service, :http_port` | Endpoint port (4000) |
| `:mycelium_service, :bearer_token` | Optional bearer token for the supervisor protocol (nil = off) |
| `:mycelium_orchestration, :mycelium_endpoint` | The address sandboxes use to reach this host — `http://host.openshell.internal:4000`, which OpenShell's proxy DNS resolves to the gateway host |

## Admin web UI

The service also hosts the Phoenix LiveView admin UI on `0.0.0.0:4001`.
Log in with an api_key credential — the UI cannot mint keys (0.1 non-goal),
so create one with the bootstrap script:

```console
cd components/mycelium-service/implementation
FORGE_LOGIN=alice PROJECT=demo mix run --no-start ../../../scripts/admin-key.exs
```

It prints the api_key to use on the login page (once; store it where you
keep secrets). Each user sees only their own project's data.

### Working in the admin UI

Everything you do acts as the user your key resolves to: agents you create
are owned by you, users you add are approved by you, and the approvals you
can decide are the ones routed to you. The same key authorizes the same
operations outside the browser (`Authorization: Bearer <key>` against
`/mycelium/v1/manage/*`).

| Primitive | What you can do in the UI |
| --- | --- |
| Agents | Add one (you become its owner) |
| Users | Add one (you are the approving user) |
| Resources | Add via a requesting agent — policy-allowed images are created immediately, anything else queues an approval |
| Connections | Create (same-owner agent pairs activate immediately; cross-owner queues an approval for the destination's owner), revoke, close |
| Approvals | Approve or deny the items queued for your project |

## Build the sandbox image

Every allowlisted image must provide `tailcat`, `curl`, and `jq` on PATH, the
supervisor at `/usr/local/bin/mycelium-supervisor`, and the sandbox policy at
`/etc/openshell/policy.yaml`. The reference build does all of this:

```console
cd components/mycelium-service/implementation/supervisor
docker build -t mycelium/agent-base:0.1 .
```

The embedded policy grants exactly two egress paths: the supervisor's `curl` to
the Mycelium endpoint (`host.openshell.internal:4000`, plain HTTP) and
`tailcat`'s HTTPS to `tailcat.dev` + `*.ipn.dev` (DERP relays — tunnels are
DERP-relayed because UDP hole-punching cannot leave the mediated sandbox).

## Walkthrough: one live connection

With the gateway running, create a project, an agent, a resource, a connection,
and provision both sandboxes on the real gateway. (Or just run `make
walkthrough`, which executes this exact flow from `scripts/demo.exs`,
self-verifies the handshake, and leaves the service running.)

```console
cd components/mycelium-service/implementation
mix run --no-halt -e '
alias Mycelium.Core
alias Mycelium.Core.Repo
{:ok, project} = Core.create_project(%{"name" => "demo", "repo_url" => "https://github.com/lesserevil/mycelium", "default_branch" => "main", "policy" => %{"image_allowlist" => ["mycelium/agent-base:0.1"]}})
{:ok, user} = Core.add_user(project, %{"forge_login" => "shedwards"})
{:ok, agent} = Core.add_agent(project, user, %{"name" => "main"})
{:ok, resource, _} = Core.request_resource(project, agent, %{"name" => "demo-db", "kind" => "database", "protocol" => "postgres", "image" => "mycelium/agent-base:0.1"})
resource_sandbox = Repo.get_by!(Mycelium.Core.Sandbox, subject_type: :resource, subject_id: resource.id)
{:ok, agent_sandbox} = Core.create_sandbox(:agent, agent.id, %{"image" => "mycelium/agent-base:0.1"})
{:ok, connection, _} = Core.connect(agent, resource, "postgres")
tls = Path.expand("~/.local/state/openshell/tls")
{:ok, client} = Openshell.Client.connect([address: System.get_env("MYCELIUM_GATEWAY_ADDRESS") || "127.0.0.1:17670", ca: System.get_env("OSX_CA") || Path.join(tls, "ca.crt"), cert: System.get_env("OSX_CERT") || Path.join(tls, "client/tls.crt"), key: System.get_env("OSX_KEY") || Path.join(tls, "client/tls.key")], 30_000)
{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, resource_sandbox)
{:ok, _} = Mycelium.Orchestration.ensure_sandbox(client, agent_sandbox)
IO.puts("demo connection=#{connection.id}")
'
```

The gateway address and mTLS credential paths default to a standard local
install; set `MYCELIUM_GATEWAY_ADDRESS` / `OSX_CA` / `OSX_CERT` / `OSX_KEY` to
override.

Both gateway sandboxes start the supervisor, which polls Mycelium through
OpenShell's mediated egress. Watch the handshake complete — within a few
seconds the resource's supervisor starts a tailcat listener and checks in its
address, and the agent's desired state gains the matching dial assignment:

```console
curl -sS -X POST -H 'Content-Type: application/json' \
  -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
# {"assignments":[{"address":"tc…","connection":<id>,"role":"dial"}]}
```

The connection's custody is durable: `Mycelium.Core.Connection.tailcat` holds
the destination address. Delete the demo sandboxes with
`openshell sandbox delete mycelium-resource-<id> mycelium-agent-<id>` when done.

## The supervisor protocol

Sandboxes speak two routes (JSON, optional bearer auth — the contract lives in
`components/mycelium-service/interfaces/mycelium-service.md`):

- `POST /mycelium/v1/poll` — body `{"sandbox": <gateway sandbox name>}`;
  returns the full desired assignment state.
- `POST /mycelium/v1/checkin` — body
  `{"sandbox": …, "role": "serve", "connection": <id>, "address": <tailcat address>}`;
  records the connection's tailcat custody.

---

## Development workflow

This project uses [Literate AI](https://github.com/jordanhubbard/literate-ai) to
keep specifications as durable authority and generate source, current tests, and a
CycloneDX source SBOM into a disposable workspace. The commands below are for
contributors, not end users.

Validate the project and inspect the exact recipe (planning does not invoke a
model or execute generated code):

```console
litai project validate
litai lock --check
litai plan samples/hello-component
```

Every non-empty initialized project begins with a portable hello Component. With an
authenticated coding CLI and the selected host toolchain, prove the complete local
lifecycle before changing it:

```console
litai rebuild samples/hello-component --project . \
  --allow-host-execution --update-receipt
```

The rebuild generates source and current tests from the specification, builds a
runnable artifact, runs both generated and independent acceptance tests, executes the
application, and commits the compact current passing receipt. Modify
`samples/hello-component/component.md` to begin the first application, or use
`litai init --empty` when no starter is wanted.

Invoke the `Execute:` command printed by rebuild with `{"name":"LitAI"}` as its one
argument. The known output is exactly
`{"greeting":"Hello, LitAI!","name":"LitAI"}`.
