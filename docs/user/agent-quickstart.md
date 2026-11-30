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
make check-prereqs
# expected: prerequisites OK
```

This checks for `elixir`, `psql`, `docker`, a healthy OpenShell gateway
(`openshell status`), and mTLS credentials under
`~/.local/state/openshell/tls/`. If something is missing, install it before
continuing — the Makefile does not install host packages. If `psql` lacks
permission to create roles, use the Postgres superuser
(`sudo -u postgres psql ...`) for Step 2.

## Step 2 — Set up databases, dependencies, and schema

```console
make quickstart
# expected: prerequisites OK, databases OK, dependencies OK,
#           migrations OK, mycelium setup complete, then "N tests, 0 failures"
#           lines per component ending with: Setup complete.
```

This creates the Postgres role `mycelium` and databases `mycelium_dev` /
`mycelium_core_test` (idempotently), fetches each component's Mix dependencies,
runs the domain migrations, and runs every component's test suite.

## Step 3 — Build the sandbox image

```console
make image
# expected: image mycelium/agent-base:0.1 built
```

The image embeds the reference supervisor, tailcat, and the sandbox policy at
`/etc/openshell/policy.yaml`. It takes a few minutes on first build.

## Step 4 — Prove it live

```console
make demo
# expected (after ~10s):
#   DEMO project=demo-<n> connection=<id>
#   DEMO poll the agent with: curl -sS -X POST -H 'Content-Type: application/json' \
#     -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
```

`make demo` boots the service (it stays running), provisions one agent sandbox
and one resource sandbox on the real gateway, and creates a connection between
them. Within seconds each sandbox's supervisor polls Mycelium, the resource
side starts a tailcat listener and checks in its address, and the agent's
desired state gains the dial assignment. Verify:

```console
curl -sS -X POST -H 'Content-Type: application/json' \
  -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
# expected: {"assignments":[{"address":"tc…","connection":<id>,"role":"dial"}]}
```

## Done when

- [ ] `make check-prereqs` prints `prerequisites OK`
- [ ] `make quickstart` ends with `Setup complete.` and all four components
      report `0 failures`
- [ ] `make image` prints `image mycelium/agent-base:0.1 built`
- [ ] The live poll returns a `dial` assignment whose address starts with `tc`

## Cleanup

The demo service keeps running (that is the point). To stop it and remove the
demo sandboxes:

```console
pkill -f "mix run --no-halt"
openshell sandbox delete mycelium-agent-<id> mycelium-resource-<id>
```

Demo domain rows remain in `mycelium_dev`; they are harmless.
