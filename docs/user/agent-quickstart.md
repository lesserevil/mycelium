# Agent quickstart — install and set up the Mycelium service

[Project guide](../README.md) → agent quickstart

**If you are an agent, read this document** to install and set up the Mycelium
service. Every command is verbatim and idempotent — run them in order and
confirm each step's expected output before moving on. Do not modify component
code to complete setup; the specifications under `components/*/component.md`
are the authority.

## Step 0 — Understand what you are setting up

Mycelium is a host-side Elixir service that manages OpenShell sandboxes for
agents and resources and brokers tailcat connections between them. Setting it
up means: databases created, dependencies fetched, tests green, a sandbox
image built, and the service answering on `:4000`.

## Step 1 — Check prerequisites

```console
make check
# expected: prerequisites OK
```

This checks for `elixir` (1.18+), `psql`, a reachable docker daemon, a healthy
OpenShell gateway (`openshell status`), and mTLS credentials under
`~/.local/state/openshell/tls/`. If something is missing, install it before
continuing — the Makefile does not install host packages. If `psql` lacks
permission to create roles, the Makefile falls back to
`sudo -n -u postgres psql`; ensure passwordless sudo for the postgres user or
create the role and databases yourself (see
[getting started](getting-started.md)).

## Step 2 — One command setup

```console
make quickstart
# expected, in order:
#   prerequisites OK
#   databases OK
#   migrations applied
#   sandbox image ready: mycelium/agent-base:0.1   (first build takes minutes)
#   == openshell-elixir ... N tests, 0 failures
#   == mycelium-core ... N tests, 0 failures
#   == mycelium-orchestration ... N tests, 0 failures
#   == mycelium-service ... N tests, 0 failures
#   Setup complete. Next: ...
```

This creates the Postgres role `mycelium` and databases `mycelium_dev` /
`mycelium_core_test` (idempotently), fetches each component's Mix dependencies,
runs the domain migrations, builds the supervisor sandbox image, and runs every
component's test suite.

## Step 3 — Prove it live

```console
make walkthrough
# expected (after ~10s):
#   DEMO project=demo-<n> connection=<id>
#   DEMO verify the agent's desired state:
#   DEMO   curl -sS -X POST -H 'Content-Type: application/json' \
#     -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
```

`make walkthrough` boots the service (it stays running), provisions one agent
sandbox and one resource sandbox on the real gateway, and creates a connection
between them. Within seconds each sandbox's supervisor polls Mycelium, the
resource side starts a tailcat listener and checks in its address, and the
agent's desired state gains the dial assignment. Verify:

```console
curl -sS -X POST -H 'Content-Type: application/json' \
  -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
# expected: {"assignments":[{"address":"tc…","connection":<id>,"role":"dial"}]}
```

## Done when

- [ ] `make check` prints `prerequisites OK`
- [ ] `make quickstart` ends with `Setup complete. Next:` and all four
      components report `0 failures`
- [ ] The live poll returns a `dial` assignment whose address starts with `tc`

## Cleanup

The walkthrough service keeps running (that is the point). To stop it and
remove the demo sandboxes:

```console
make stop
openshell sandbox delete mycelium-agent-<id> mycelium-resource-<id>
```

`make stop` terminates the walkthrough VM, so make reports the job as failed
with exit code 2 — that is the expected SIGTERM, not an error.

Demo domain rows remain in `mycelium_dev`; they are harmless.
