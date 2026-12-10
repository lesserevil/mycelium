---
namespace: mycelium
version: 0.1.0
display_name: Mycelium Web Admin
profiles:
  - library
sample: false
provides:
  - name: mycelium.mycelium-web
    version: 0.1.0
    interface:
      uri: interfaces/mycelium-web.md
      pin: null
requires:
  - requirement_id: manage-api
    capability: mycelium.mycelium-manage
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
    capability_contract: mycelium.mycelium-web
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
# Mycelium Web Admin

This Component is Mycelium's user-facing admin web UI: a Phoenix LiveView
application that lets an approved human user see their project's agents,
resources, sandboxes, connections, and approval queue, and act on the two
0.1 mutations — deciding approvals and revoking connections. It is a library
Component: a consuming application (the service) supervises its endpoint.

```mermaid
flowchart LR
    B["Browser"] <-->|LiveView WebSocket| E["Mycelium.Web.Endpoint"]
    E --> LV["LiveViews"]
    LV --> C["Core domain"]
    E -->|login: api_key| C
```

## Application contract

| Concern | Decision |
| --- | --- |
| Component kind | `library` profile (no product entrypoint) |
| Hex package name | `mycelium_web` |
| Module namespace | `Mycelium.Web` |
| UI stack | Phoenix LiveView (HEEx templates); endpoint adapter `Bandit` |
| Hex dependencies | `phoenix`, `phoenix_live_view`, `phoenix_html`, `plug`, `jason`, `bandit` — no other runtime deps; **no core-domain dependency** |
| Data access | Every read and mutation goes through the service's management API over HTTP (`:httpc` + Jason; configured base URL). The Component SHALL NOT depend on the core domain, its context, or its Repo — no backdoors |
| Asset policy | Zero Node build chain: serve `phoenix.js` and `phoenix_live_view.min.js` from the Hex packages' `priv/static`; presentation styling lives in one static stylesheet (`priv/static/assets/app.css`) implementing the NVIDIA-build look: near-black canvas, NVIDIA-green accents, dark card surfaces with thin borders, uppercase tracked headings, sharp corners |
| Auth 0.1 | Login exchanges an `api_key` credential for a signed session cookie via the management API; the session carries the presented key, which the server forwards as the Bearer credential on every API call |
| Hosting | The consuming application supervises `Mycelium.Web.Endpoint` (default port 4001, configurable) |

## Authentication

### Requirement: Login exchanges an api_key credential for a session

`POST /login` SHALL accept an `api_key` credential secret, resolve it
**through the management API's session endpoint** to an approved user,
refuse failures (401, indistinguishable between a bad key and an
unapproved user — the API returns the same shape for both), and on success
establish a signed session cookie naming the user and carrying the
presented key for forwarded authorization. `POST /logout` SHALL clear the
session. Login pages and the session cookie SHALL use the standard Plug
session and CSRF protections.

#### Scenario: Valid key of an approved user logs in

- **WHEN** `POST /login` presents the secret of an existing `api_key`
  credential belonging to an approved user
- **THEN** the response sets a signed session cookie and subsequent
  LiveView navigation is authenticated as that user

#### Scenario: Unapproved user's key is refused like a bad key

- **WHEN** `POST /login` presents a valid key of an unapproved user, or an
  unknown secret
- **THEN** the response is 401 with the same generic error in both cases

### Requirement: Every admin page requires an authenticated approved user

All admin LiveViews SHALL mount only with a session resolving to an existing
approved user; anything else SHALL be redirected to `/login`. A user SHALL
see only rows belonging to their own project (the user's project scope);
data of other projects SHALL NOT be rendered.

#### Scenario: Unsigned access is redirected

- **WHEN** a browser opens an admin LiveView without a valid session
- **THEN** it is redirected to `/login` and no domain data is rendered

## Pages and actions

### Requirement: Dashboard summarizes the user's project

The dashboard SHALL show, for the logged-in user's project: users (approved
and pending), agents, resources, sandboxes with their cached gateway state,
active connections, and the count of pending approvals. Each summary entry
SHALL link to its list page.

#### Scenario: Dashboard reflects domain state

- **WHEN** the user's project has two agents, one pending approval, and one
  active connection
- **THEN** the dashboard renders those counts and the pending-approval
  count links to the approvals page

### Requirement: The approval queue is decidable in the UI

The approvals page SHALL list pending approvals of the user's project with
their kind, requester, target, and age, each with Approve and Deny actions
that go through the management API's decide endpoint (which applies
`Mycelium.Core.decide_approval/3` with the authenticated user as the
decider). Core's own trust rules apply unchanged: a user who is not the
destination agent's owner SHALL see the decision refused by the API, and
the UI SHALL surface that refusal without retrying. Decided approvals
SHALL remain visible with their decision, decider, and timestamp.

#### Scenario: Destination owner approves a queued connection

- **WHEN** the destination agent's owner clicks Approve on a pending
  `connect_agents` approval
- **THEN** the approval is decided, the connection activates, and the
  connections page reflects it on the next refresh

#### Scenario: Non-owner decision is refused by core

- **WHEN** a user who is not the destination agent's owner submits a
  decision on a `connect_agents` approval
- **THEN** the UI shows core's refusal and the approval remains pending

### Requirement: The project's primitives are creatable from the UI

The admin pages SHALL offer create flows backed by the management API's
create endpoints (which apply the core mutations under the authenticated
user's identity), scoped to the logged-in user's project:

- **Agents** — a create form (name) posting to the agents create endpoint.
- **Users** — a create form (forge login) posting to the users create
  endpoint; the API makes the authenticated user the approving user.
- **Resources** — a create form (name, kind, protocol, image, requesting
  agent) posting to the resources create endpoint; the UI SHALL show which
  outcome the API returned — the resource created by policy or an
  `add_resource` approval queued.
- **Connections** — a create form (source agent, destination agent or
  resource, protocol, optional port) posting to the connections create
  endpoint; the UI
  SHALL show whether the connection auto-activated or queued a
  `connect_agents` approval for the destination owner.

A refused create or edit (API 422) SHALL surface the API's message without
retrying. Deletes use the API's delete operations; core's protections
(active connections, agent ownership, the last approved user) surface as
refusals.

#### Scenario: Creating an agent from the UI

- **WHEN** the user submits the agent form with a name
- **THEN** `add_agent/3` runs with the logged-in user as owner and the new
  agent appears in the list

#### Scenario: A cross-owner connection request queues an approval

- **WHEN** the user creates a connection whose destination agent has a
  different owner
- **THEN** the UI reports that an approval was queued, the approval queue
  shows it, and the destination owner can decide it there

#### Scenario: A resource request reports its outcome

- **WHEN** the user submits the resource form for a policy-allowed image
- **THEN** the resource is created and listed; for a non-allowlisted image
  the UI reports that an approval was queued instead

### Requirement: Connections can be revoked or closed

The connections page SHALL offer Revoke and Close on active connections,
calling the management API's connection-state endpoint (which applies
`Mycelium.Core.set_connection_state/3`). Revoked and closed connections
SHALL remain listed with their state.

#### Scenario: Revoke moves an active connection to revoked

- **WHEN** the user revokes an active connection
- **THEN** `set_connection_state/3` records `revoked` and the row shows
  `revoked` on the next refresh

### Requirement: Registries offer inline updates and deletes

The agents, users, and resources pages SHALL offer, per row: an inline edit
(rename for agents and users; name/kind/protocol for resources) and a
Delete action — both through the management API's update/delete
operations, with core's protections surfacing as refusals.

#### Scenario: An agent rename flows through the API

- **WHEN** the user saves an agent's inline rename
- **THEN** the list shows the new name, and a non-owner's rename is
  refused with the API's message

#### Scenario: A delete refusal is surfaced

- **WHEN** the user deletes a user who owns agents
- **THEN** the UI shows core's refusal and the user remains listed

### Requirement: Views refresh without a manual reload

Each admin LiveView SHALL refresh its data on a fixed server-side interval
while connected (no PubSub in 0.1) and immediately after handling one of its
own actions. A page SHALL reflect an externally made change (for example an
approval decided by another user) within one refresh interval.

#### Scenario: Externally decided approval appears without reload

- **WHEN** a pending approval is decided outside the browser (for example
  via `mix run -e`) while the approvals page is open
- **THEN** the page shows the new state within one refresh interval without
  user action

### Requirement: Presentation follows the NVIDIA-build look and feel

The admin pages SHALL be styled by a single served stylesheet with the
NVIDIA-build design language: near-black canvas, NVIDIA-green accent,
dark bordered card surfaces, uppercase tracked headings, and sharp
corners. Styling SHALL be CSS only — no fonts, images, or scripts fetched
from third parties, and no Node build step. Content semantics (the data
each page shows) are unchanged by this requirement.

#### Scenario: Pages render fully styled without any third-party fetch

- **WHEN** a browser loads any admin page with third-party requests blocked
- **THEN** the page renders with the complete dark theme from local assets
  only

## Data access rules

- The web Component SHALL NOT depend on the core domain: no `Mycelium.Core`
  imports, no Repo access, no direct schema queries. All reads and mutations
  go through the service's management API over HTTP, authenticated with the
  logged-in user's forwarded api_key — the service resolves the actor and
  applies the trust rules at the boundary.
- API failures (connection refused, 5xx) SHALL surface as a page-level
  error message; the UI SHALL NOT retry mutations automatically.
- The web Component SHALL NOT call the OpenShell gateway or tailcat; the
  API responses carry the cached state the core domain stores.

## Non-goals for 0.1.0

Deleting or attribute-editing projects or credentials from the UI
(credential management is operator tooling; project deletion would need
project-scoped cascade design); per-user approval of new users beyond the
create flow's approver; PubSub push updates; multi-project switching in one
session; TLS termination and any deployment concern (the host owns the
listener); theming beyond the single NVIDIA-build stylesheet (no per-user
or per-project themes).
