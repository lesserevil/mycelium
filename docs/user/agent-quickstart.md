# Agent quickstart — install and set up the Mycelium service

[Project guide](../README.md) → agent quickstart

**If you are an agent, read this document** to install and set up the Mycelium
service on a fresh box. Every command is verbatim and idempotent — run them in
order and confirm each step's expected output before moving on. Do not modify
component code to complete setup; the specifications under
`components/*/component.md` are the authority.

## Step 0 — Understand what you are setting up

Mycelium is a host-side Elixir service that manages OpenShell sandboxes for
agents and resources and brokers tailcat connections between them. Setting it
up means: host packages installed, an OpenShell gateway running, databases
created, dependencies fetched, tests green, a sandbox image built, and the
service answering on `:4000`.

Assumptions: a Debian/Ubuntu-class Linux box with a kernel of 6.1 or newer
(Landlock ABI v3 — older kernels cannot start sandboxes), outbound internet on
443 (image build downloads; tailcat tunnels relay through DERP), and a user
with sudo.

## Step 1 — Install host packages

```console
sudo apt-get update
sudo apt-get install -y elixir erlang postgresql docker.io curl jq git
elixir --version
# expected: Elixir 1.18+ ... and Erlang/OTP 27+
sudo usermod -aG docker $USER
```

Ubuntu 26.04+ ships Elixir 1.18 / OTP 27 in the universe repo. On older
distros (e.g. Ubuntu 24.04) the apt packages are too old — install the
precompiled builds per <https://elixir-lang.org/install> instead, then
continue. The `usermod` needs a re-login (or `newgrp docker`) before Docker
socket access works for this user.

## Step 2 — Install OpenShell and start the gateway

```console
curl -LsSf https://raw.githubusercontent.com/ai-openshell/openshell/main/install.sh | sh
openshell version
# expected: 0.1.x — Mycelium's SDK speaks the 0.1 gateway API; a 0.0.x
# gateway fails at provisioning (see Troubleshooting)
openshell status
# expected: the CLI reports a healthy local gateway
sudo loginctl enable-linger $USER
```

The installer runs the gateway as a systemd user service at
`https://127.0.0.1:17670` and generates mTLS credentials at
`~/.local/state/openshell/tls/` — exactly the paths Mycelium's walkthrough
expects. Linger keeps the gateway running after you log out.

## Step 3 — Get the code

```console
git clone https://github.com/lesserevil/mycelium
cd mycelium
```

## Step 4 — Databases, dependencies, migrations, image, tests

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
`mycelium_core_test` (idempotently, via `sudo -n -u postgres` — ensure
passwordless sudo for the postgres user, or create the role and databases
yourself per [getting started](getting-started.md)), fetches each component's
Mix dependencies, runs the domain migrations, builds the supervisor sandbox
image, and runs every component's test suite.

## Step 5 — Prove it live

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
between them. It assumes the gateway answers at `127.0.0.1:17670` and mTLS
credentials are at their default path — set `MYCELIUM_GATEWAY_ADDRESS` (and
`OSX_CA`/`OSX_CERT`/`OSX_KEY`) to override. Within seconds each sandbox's
supervisor polls Mycelium, the resource side starts a tailcat listener and
checks in its address, and the agent's desired state gains the dial
assignment. Verify:

```console
curl -sS -X POST -H 'Content-Type: application/json' \
  -d '{"sandbox":"mycelium-agent-<id>"}' http://127.0.0.1:4000/mycelium/v1/poll
# expected: {"assignments":[{"address":"tc…","connection":<id>,"role":"dial"}]}
```

## Done when

- [ ] `elixir --version` reports Elixir 1.18+ on OTP 27+
- [ ] `openshell status` reports a healthy gateway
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
with exit code 2 — that is the expected SIGTERM, not an error. Demo domain rows
remain in `mycelium_dev`; they are harmless.

## Troubleshooting (from real installs)

Symptoms seen on the first fresh-box install, with causes and fixes:

**`workspace '<garbage bytes>default' not found` at provisioning, or any
failure where the workspace name looks like wire bytes.**
The gateway is 0.0.x but the Mycelium SDK speaks the 0.1 API — a 0.1-era
`WorkspaceSelector` serialized into a field the old gateway reads as a plain
string. Check `openshell version` (need 0.1.x) and
`systemctl --user cat openshell-gateway` for drop-ins: an `ExecStart` override
pinning an old gateway binary (for example a pre-0.1 "persona" fix) silently
regresses the version. Disable the drop-in, `systemctl --user daemon-reload`,
restart. A 0.0.x gateway and Mycelium cannot share a gateway instance.

**Gateway exits on startup with `protobuf decode error ... invalid wire
type`.**
The gateway's state DB (`~/.local/state/openshell/gateway/openshell.db`) was
written by 0.0.x and is not decodable under the 0.1 schema. Move it aside
(`mv openshell.db openshell.db.pre-0.1.11` — include the `-shm`/`-wal`
companions) and restart; the gateway recreates a fresh `default` workspace.
mTLS credentials under `~/.local/state/openshell/tls/` are unaffected.

**Walkthrough service dies when run under a timeout.**
`mix run --no-halt` under a shell timeout is killed with SIGTERM (exit 2/143)
when the timeout lapses — the same expected exit as `make stop`. Use
`make service` for a service meant to stay up.
