---
namespace: mycelium
version: 0.1.0
display_name: Mycelium Manage API
profiles:
  - library
sample: false
provides:
  - name: mycelium.mycelium-manage
    version: 0.1.0
    interface:
      uri: interfaces/mycelium-manage.md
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
    capability_contract: mycelium.mycelium-manage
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
# Mycelium Manage API

This Component IS Mycelium's management API: one operation set for every
user-facing application action — session resolution, project summary, and
the create/list/decide/state operations over the project's agents, users,
resources, connections, and approvals. Transports (an HTTP JSON adapter in
the service, the admin UI's LiveView socket) are adapters over this
surface; no user-facing client reaches the core domain by any other route.

```mermaid
flowchart LR
    U["HTTP client"] --> H["Service HTTP adapter"]
    B["Browser (LiveView socket)"] --> LV["Admin UI"]
    H --> M["Mycelium.Manage.call/3"]
    LV --> M
    M --> C["Core domain (trust rules)"]
```

## Application contract

| Concern | Decision |
| --- | --- |
| Component kind | `library` profile (no product entrypoint) |
| Hex package name | `mycelium_manage` |
| Module namespace | `Mycelium.Manage` |
| Hex dependencies | `ecto_sql`, `postgrex`, `jason` only (the domain's persistence stack); core arrives via capability requirement |
| Entry shape | `Mycelium.Manage.call(api_key, operation, params)` — string operation, string-keyed params, string-keyed results |
| Auth | Every call carries an api_key; the key resolves to the actor per call |
| Scope | Every result is scoped to the actor's project; foreign identifiers are unknown |

### Requirement: Every call authenticates and scopes

`call/3` SHALL resolve the api_key to exactly one `api_key` credential's
owner and refuse — indistinguishably — unknown keys and keys of unapproved
users (`:unauthorized`), except for the `session.resolve` operation, which
authenticates by the secret in its params. The resolved user is the actor
for every mutation: `call/3` SHALL pass that user to the core mutation so
core's trust rules (destination-owner decisions, approved-owner creation)
apply unchanged. Every read and mutation SHALL be scoped to the actor's
project; identifiers belonging to other projects SHALL be unknown
(`:not_found`).

#### Scenario: A call acts as its key's owner

- **WHEN** `call/3` creates an agent with an approved user's key
- **THEN** the agent's owner is that user, exactly as if the user had run
  the mutation directly

#### Scenario: Foreign-project identifiers are unknown

- **WHEN** a call references a connection id belonging to another project
- **THEN** the result is `:not_found` and no state changes

### Requirement: The operation set maps the domain mutations

`call/3` SHALL implement the operations named in the public interface:
session resolution, project summary counts, list-and-create for agents,
users, and resources, list/create/state for connections, and
list-and-decide for approvals. Creation results SHALL state the domain
outcome (created versus approval queued). Refusals SHALL map to `:refused`
carrying core's message; malformed params to `:invalid`; unknown
operations to `:invalid`.

#### Scenario: A queued creation says so

- **WHEN** a connection is created between agents with different owners
- **THEN** the result carries the queued outcome and the approval appears
  in the queue for the destination's owner

## Non-goals for 0.1.0

HTTP, JSON, or any transport concern (adapters own those); deletes or
attribute-edits of domain rows (queue item CORE-001); project management
(create_project stays with `mix run -e` bootstrap); credential management
beyond reading api_keys for authentication.
