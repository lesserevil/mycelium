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
  - requirement_id: core-domain
    capability: mycelium.mycelium-core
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
| Hex dependencies | `phoenix`, `phoenix_live_view`, `phoenix_html`, `plug`, `jason`, `bandit` — no other runtime deps |
| Asset policy | Zero Node build chain: serve `phoenix.js` and `phoenix_live_view.min.js` from the Hex packages' `priv/static`; presentation styling lives in one static stylesheet (`priv/static/assets/app.css`) implementing the NVIDIA-build look: near-black canvas, NVIDIA-green accents, dark card surfaces with thin borders, uppercase tracked headings, sharp corners |
| Auth 0.1 | Login exchanges an `api_key` credential for a signed session cookie; approved users only |
| Hosting | The consuming application supervises `Mycelium.Web.Endpoint` (default port 4001, configurable) |

## Authentication

### Requirement: Login exchanges an api_key credential for a session

`POST /login` SHALL accept an `api_key` credential secret, resolve it to
exactly one user whose credential kind is `api_key`, refuse users whose
`approved` flag is false (401, indistinguishable from a bad key), and on
success establish a signed session cookie naming the user. `POST /logout`
SHALL clear the session. Login pages and the session cookie SHALL use the
standard Plug session and CSRF protections; failures SHALL NOT reveal
whether the key or the approval state failed.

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
that call `Mycelium.Core.decide_approval/3` with the logged-in user as the
decider. Core's own trust rules apply unchanged: a user who is not the
destination agent's owner SHALL see the decision refused by core, and the UI
SHALL surface that refusal without retrying. Decided approvals SHALL remain
visible with their decision, decider, and timestamp.

#### Scenario: Destination owner approves a queued connection

- **WHEN** the destination agent's owner clicks Approve on a pending
  `connect_agents` approval
- **THEN** the approval is decided, the connection activates, and the
  connections page reflects it on the next refresh

#### Scenario: Non-owner decision is refused by core

- **WHEN** a user who is not the destination agent's owner submits a
  decision on a `connect_agents` approval
- **THEN** the UI shows core's refusal and the approval remains pending

### Requirement: Active connections can be revoked

The connections page SHALL list the user's project's connections with
source, destination, protocol, state, and tailcat custody when present. An
active connection SHALL offer Revoke, which calls
`Mycelium.Core.set_connection_state/3` to move it to `revoked`. Revoked and
closed connections SHALL remain listed with their state.

#### Scenario: Revoke moves an active connection to revoked

- **WHEN** the user revokes an active connection
- **THEN** `set_connection_state/3` records `revoked` and the row shows
  `revoked` on the next refresh

### Requirement: Read-only registries are viewable

The agents, users, and resources pages SHALL list the user's project's rows
with their owning user and sandbox state where applicable. These pages SHALL
offer no mutation controls in 0.1.

#### Scenario: Registry pages are read-only

- **WHEN** the user opens the agents, users, or resources page
- **THEN** every row is rendered read-only with no state-changing controls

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

- All mutations go through the `Mycelium.Core` context module; the web
  Component SHALL NOT insert into or update schema tables directly.
- Reads MAY query the core schemas through the domain's Repo; the consuming
  application owns Repo supervision and configuration.
- The web Component SHALL NOT call the OpenShell gateway or tailcat; it
  renders cached state the core domain stores.

## Non-goals for 0.1.0

Creating or editing projects, users, agents, resources, or credentials from
the UI (bootstrap stays with `mix run -e`); per-user approval of new users;
PubSub push updates; multi-project switching in one session; TLS termination
and any deployment concern (the host owns the listener); theming beyond the
single NVIDIA-build stylesheet (no per-user or per-project themes).
