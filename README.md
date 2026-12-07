# Mycelium

Project-level, multi-user sandbox manager for AI agents. Mycelium provisions
[NVIDIA OpenShell](https://docs.nvidia.com/openshell/) sandboxes for agents and
resources, wires them together with [tailcat](https://github.com/tailscale/tailcat)
interconnects, and centrally manages sandbox configuration and trust — while the
OpenShell gateway stays the sole owner of sandboxing and isolation.

> **If you are an agent:** read
> [docs/user/agent-quickstart.md](docs/user/agent-quickstart.md) to install and
> set up the Mycelium service. Humans: start with
> [getting started](docs/user/getting-started.md).

```mermaid
flowchart LR
    S["Sandbox supervisor<br/>(inside every sandbox)"] -->|"check-in / poll"| E["Mycelium service<br/>(HTTP, :4000)"]
    E --> O["Orchestration"]
    O --> C["Core domain<br/>(Postgres)"]
    O -->|"gRPC, mTLS"| G["OpenShell gateway"]
    A["Agent sandbox"] <-->|"tailcat tunnel"| R["Resource sandbox"]
```

## Status (0.1.0, development)

Working end to end: agent and resource sandboxes provisioned on a live OpenShell
gateway from a supervisor-bearing image, in-sandbox supervisors checking in real
tailcat listener addresses through OpenShell's mediated egress, and desired-state
(serve/dial) computed and served to every sandbox. Not yet built: connection
ports (tunnels are stdio pipes in 0.1), agent↔agent connections and the
cross-user approval flow, user-facing management APIs.

## How it works

- **Mycelium is the trusted control plane.** It runs on the host, outside every
  sandbox, and is the only component that talks to the OpenShell gateway.
- **One sandbox per subject.** Every agent and resource gets at most one sandbox
  row; the sandbox runtime (Docker/Podman/…) belongs to the gateway, never to
  Mycelium.
- **Trust is explicit.** Users approve users; agents are trusted once added by an
  approved user; agent→resource connections auto-approve within project policy
  (image allowlist, resource caps); agent→agent contact across users needs the
  destination agent's owner to approve.
- **Sandboxes are default-deny.** Each sandbox runs the Mycelium reference
  supervisor as its main process: it polls Mycelium for desired state, starts a
  tailcat listener per `serve` assignment and checks in its address, dials each
  `dial` assignment, and tears down on revocation. Its only egress is the
  check-in/poll endpoint and tailcat's DERP relays, granted by the policy baked
  into the image.

## Components

Each component is specification-led; its `component.md` is the authority.

| Component | Owns |
| --- | --- |
| [`openshell-elixir`](components/openshell-elixir/component.md) | Elixir gRPC client for the OpenShell gateway (mTLS, sandboxes, workspaces) |
| [`mycelium-core`](components/mycelium-core/component.md) | Postgres domain: projects, users, agents, resources, sandboxes, connections — and the trust rules |
| [`mycelium-orchestration`](components/mycelium-orchestration/component.md) | Gateway binding, desired-state computation, check-ins and connection custody |
| [`mycelium-service`](components/mycelium-service/component.md) | The running service: HTTP check-in/poll endpoint, agent provisioning, reference supervisor + sandbox image |
| [`legacy-project-wrapper`](components/legacy-project-wrapper/component.md) | The adopted original Elixir scaffold (retained source) |

## Getting started

See [docs/user/getting-started.md](docs/user/getting-started.md) for
prerequisites, running the service and tests, building the sandbox image, and a
live walkthrough. `make quickstart` does the setup (databases, dependencies,
migrations, image, tests); `make walkthrough` proves a live connection.

**If you are an agent** (or want a hands-off setup on a fresh box), read
[docs/user/agent-quickstart.md](docs/user/agent-quickstart.md) — it installs
every host package, starts the OpenShell gateway, and brings the Mycelium
service up, verbatim and idempotent, with expected outputs at each step.

## Development

This project is built with [Literate AI](https://github.com/jordanhubbard/literate-ai)
and follows its specification-led lifecycle: **a component's spec is written and
locked before any implementation**, and authority changes require re-locking
every component and re-recording the review marker (see
[design traceability](docs/architecture/design-traceability.md)).

```console
litai verify          # full project gate
mix test              # per component, under components/<name>/implementation
```

Licensed under the [Apache License 2.0](LICENSE).
