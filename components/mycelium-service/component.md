---
namespace: mycelium
version: 0.1.0
display_name: Mycelium Service
profiles:
  - library
sample: false
provides:
  - name: mycelium.mycelium-service
    version: 0.1.0
    interface:
      uri: interfaces/mycelium-service.md
      pin: null
  - name: sample.portable-app
    version: 1.0.0
    interface: null
requires:
  - requirement_id: core-domain
    capability: mycelium.mycelium-core
    version_range: ">=0.1,<1"
    dependency_kind: runtime
    optional: false
    constraints: []
  - requirement_id: orchestration
    capability: mycelium.mycelium-orchestration
    version_range: ">=0.1,<1"
    dependency_kind: runtime
    optional: false
    constraints: []
  - requirement_id: manage-api
    capability: mycelium.mycelium-manage
    version_range: ">=0.1,<1"
    dependency_kind: runtime
    optional: false
    constraints: []
  - requirement_id: web-admin
    capability: mycelium.mycelium-web
    version_range: ">=0.1,<1"
    dependency_kind: runtime
    optional: false
    constraints: []
authoring_inputs:
  - kind: specification-to-source-skill
    uri: skills/specification-to-source/portable-application-implementation/SKILL.md
  - kind: specification-to-source-skill
    uri: skills/specification-to-source/portable-specification-planning/SKILL.md
workflow_definition:
  uri: workflows/production/staging/dev/workflow.md
routing_policy:
  uri: routing/production/staging/dev/routing.json
flavor_slots:
  - slot_id: build-system
    axis: build.system
    cardinality: exactly-one
    capability_contract: mycelium.mycelium-service
  - slot_id: language
    axis: implementation.language-ecosystem
    cardinality: exactly-one
    capability_contract: sample.portable-app
  - slot_id: os
    axis: platform.os
    cardinality: exactly-one
    capability_contract: sample.portable-app
  - slot_id: toolchain
    axis: toolchain
    cardinality: zero-or-one
    capability_contract: sample.portable-app
entrypoints: []
acceptance_contracts: []
source_dependencies: []
---
# Mycelium Service

This Component hosts the supervisor coordination surface and the
service-level operations that assemble Mycelium's pieces: the HTTP
check-in/poll endpoint that sandboxes talk to, agent sandbox provisioning,
and the reference supervisor that ships inside allowlisted images. Its own
application module is the running Mycelium service: it supervises the core
domain's Repo and the endpoint.

```mermaid
flowchart LR
    S["Sandbox supervisor"] -->|check-in / poll| E["Mycelium.Service.Endpoint"]
    E --> O["Orchestration"]
    O --> C["Core domain"]
    O -->|gateway RPCs| G["OpenShell gateway"]
```

## Application contract

| Concern | Decision |
| --- | --- |
| Component kind | `library` profile (no product entrypoint) |
| Hex package name | `mycelium_service` |
| Module namespace | `Mycelium.Service` |
| Hex dependencies | `plug`, `bandit`, and `jason` only — endpoint stack; domain and orchestration come from capability requirements |
| Endpoint routes | `POST /mycelium/v1/checkin` and `POST /mycelium/v1/poll`, JSON bodies |
| Auth | optional bearer token; when configured, requests without it are refused |
| Reference supervisor | ships under `supervisor/` as the contract reference for image authors |
| Web admin hosting | supervises `Mycelium.Web.Endpoint` beside the service endpoint |

## Hosting the web admin

The service application SHALL supervise `Mycelium.Web.Endpoint` (capability
`mycelium.mycelium-web`) alongside its own endpoint, supplying
`secret_key_base` and the web endpoint's port configuration. The service's
own routes and behavior are unchanged by this; the web admin is a separate
listener so sandbox traffic and browser traffic fail independently.

### Requirement: The web admin endpoint is hosted but isolated

The service SHALL supervise the web admin endpoint and SHALL keep its
failure domain separate from the check-in/poll endpoint: a crash of the web
endpoint SHALL NOT stop the service endpoint, and vice versa.

#### Scenario: Web endpoint crash leaves the service endpoint serving

- **WHEN** `Mycelium.Web.Endpoint` exits
- **THEN** the service endpoint continues accepting check-in and poll
  requests without restart

## Supervisor protocol surface

The endpoint implements the protocol owned by `mycelium-orchestration`:

- **check-in** — `POST /mycelium/v1/checkin` with body
  `{"sandbox": <gateway sandbox name>, "role": "serve", "connection": <id>,
  "address": <tailcat address>}`. The service resolves the sandbox row by
  gateway name and delegates to `register_check_in/4`. Success returns
  `{"ok": true}`; failures return a structured error body with an HTTP
  status.
- **poll** — `POST /mycelium/v1/poll` with body `{"sandbox": <gateway
  sandbox name>}`. The service resolves the sandbox row by gateway name and
  returns `{"assignments": [...]}` — the full desired state from
  `pending_assignments/1`.

### Requirement: Check-in delegates with validation, never trusts the payload

The endpoint SHALL refuse requests whose sandbox name does not resolve to a
bound domain sandbox row, whose body is not valid JSON, or whose bearer
token (when configured) does not match. Valid requests SHALL delegate to
the orchestration surface and map its results to HTTP responses: success
200, refused 404 (unknown sandbox) or 401 (auth), malformed 400. Errors
SHALL NOT echo credentials or gateway internals.

#### Scenario: Unknown sandbox name is refused

- **WHEN** a check-in names a sandbox that has no bound domain row
- **THEN** the response is 404 with a structured error and no domain
  mutation occurs

### Requirement: Poll returns the desired state as JSON

The poll endpoint SHALL return exactly the assignments computed by
`pending_assignments/1` for the resolved sandbox, encoded as JSON with
string keys. An unresolvable sandbox SHALL return 404.

#### Scenario: Poll shape matches the supervisor contract

- **WHEN** a supervisor polls a sandbox with one pending serve assignment
- **THEN** the response body is
  `{"assignments": [{"role": "serve", "connection": <id>}]}`

### Requirement: Agent sandbox provisioning is one operation

`provision_agent_sandbox/3` SHALL create the agent's domain sandbox row (via
the core context's sandbox creation function) and bind it to a real gateway
sandbox in one call, refusing agents that already have a bound row. It
SHALL NOT bypass the orchestration surface's allowlist and one-time-create
rules.

#### Scenario: Provisioning an agent is idempotent-refusing

- **WHEN** `provision_agent_sandbox/3` runs for an agent whose sandbox row
  is already bound
- **THEN** the call is refused with a structured error and no gateway
  sandbox is created

### Requirement: The reference supervisor implements the contract

The reference supervisor under `supervisor/` SHALL: poll on an interval,
start one `tailcat` listener per serve assignment and check in its address,
dial each dial assignment, tear down listeners and tunnels when their
assignments disappear, and exit non-zero when the endpoint is unreachable
for a sustained period. A serve assignment that carries a `port` SHALL run
`tailcat serve <port>` so the destination service is published through the
interconnect; the matching dial assignment SHALL run `tailcat <address>
<port>` so the source sandbox reaches the destination service at
`localhost:<port>`. Portless assignments keep the 0.1 stdio-pipe behavior.

#### Scenario: Supervisor reconciles a revoked connection

- **WHEN** a connection the supervisor is tunneling disappears from the poll
  response
- **THEN** the supervisor stops that tunnel and listener within one poll
  interval

## Management API

The service exposes the `mycelium.mycelium-manage` capability over HTTP:
a thin JSON adapter at `POST /mycelium/v1/manage/session` and, under
`/mycelium/v1/manage/*`, endpoints mapping one-to-one to the operations
documented in that capability's interface. The adapter owns transport
concerns only — authentication material extraction, status-code mapping,
JSON encoding; the operation semantics (authentication, scoping, trust
rules) live in the manage capability. This is the only path by which
user-facing clients touch the domain: clients SHALL NOT reach the core
context or its Repo by any other route.

### Requirement: The HTTP adapter is thin and faithful

The adapter SHALL forward the request's `Authorization: Bearer <api_key>`
credential (or, for the session endpoint, the body secret) to
`Mycelium.Manage.call/3` unmodified, and map its results: `:unauthorized`
→ 401, `:not_found` → 404, `:refused` → 422 with the API's message,
`:invalid` → 400, success → 200 (201 for created outcomes, 202 for
queued). The adapter SHALL add no authorization, scoping, or mutation
logic of its own — anything it needs beyond forwarding is a missing
operation in the manage capability, not adapter code.

#### Scenario: A queued creation maps to 202 with the outcome

- **WHEN** a connection request between different owners is submitted
- **THEN** the response is 202 with the queued outcome, and the approval
  appears in the queue for the destination's owner

#### Scenario: The adapter adds nothing

- **WHEN** the same operation is invoked through the UI socket path with
  the same key
- **THEN** the observable effect is identical to the HTTP path

## Non-goals for 0.1.0

Gateway sandbox stop/start/exec and multi-replica deployments. (User-facing
management APIs, the approval workflows UI, and connection ports are now in
scope: the management API here, the `mycelium-web` Component hosted here, and
port-level serving in the supervisor.)
