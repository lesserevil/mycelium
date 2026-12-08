# Active work

This file is the durable resumption queue for user-directed and discovered work. Before
implementation, follow `skills/agent/record-user-directed-work/SKILL.md`.
Keep detailed designs in focused roadmap documents and link them here.
Record release scope in the [release-goal manifest](release-goals.json); the release
gate cross-checks it against this queue.

## Detailed-roadmap lifecycle

This file is the sole resumable queue. Create a supporting file beneath `docs/roadmap/`
only when one item cannot keep a program's rationale, ordering, and acceptance contract
readable. Put this visible header immediately after the detailed document's title:

```markdown
- **Status:** active
- **Owning queue item:** [AREA-NNN](active-work.md#area-nnn-heading)
- **Completion / archival evidence:** pending while AREA-NNN remains open
```

Status is exactly `active`, `partial`, `deferred`, `completed`, or `historical`. The
owner must resolve to a checkbox or named program heading in this file. A terminal state
requires linked evidence. Keep a completed plan here only when doing so preserves useful
inbound links; move substantial closed programs beneath `docs/history/roadmap/`, retain
their owner, and mark them `historical`. Do not create a separate file for an ordinary
queue item or let `docs/roadmap/` become a plan archive.

## P0

### [ ] CONN-001 — Connection ports over tailcat

- **Owner:** mycelium-orchestration / mycelium-service
- **Direction:** Turn the stdio-pipe tunnels of 0.1 into usable service
  connections: a resource sandbox serves a port (`tailcat serve <port>`), the
  agent's supervisor forwards it (`tailcat <addr> <port>`), and the connection
  row records the port so the desired state carries it.
- **Conclusion:** State the evidence-backed implementation boundary.
- **Depends on:** none (0.1 stdio tunnels are live end to end)
- **Implementation:**
  - [ ] Extend the connection schema and desired-state payloads with the port.
  - [ ] Extend the reference supervisor to serve/forward ports.
  - [ ] Prove a real protocol (postgres) through the tunnel.
- **Evidence:**
  - [ ] Live end-to-end test: a client in the agent sandbox reaches the
        resource's port through the tailcat tunnel.

### [ ] AGENT-002 — Agent↔agent connections and the approval flow

- **Owner:** mycelium-core / mycelium-orchestration
- **Direction:** Wire the trust model's agent→agent path end to end: same-owner
  auto-approval, cross-user approval by the destination agent's owner, and the
  resulting serve/dial assignments.
- **Conclusion:** State the evidence-backed implementation boundary.
- **Depends on:** none
- **Implementation:**
  - [ ] Approval surface for pending cross-user connections.
  - [ ] Desired-state and custody for agent↔agent pairs.
- **Evidence:**
  - [ ] Live test: cross-user connection requires destination-owner approval;
        same-owner connects immediately.

### [ ] API-003 — User-facing management surface

- **Owner:** mycelium-manage / mycelium-web / mycelium-service
- **Direction:** A web admin UI (user direction: Phoenix LiveView) so the
  domain is drivable by humans without `mix run -e` — and per later user
  direction, **all application work goes through the API: no backdoors**.
  The management API is its own Component (`mycelium-manage`:
  `Mycelium.Manage.call/3`, one documented operation set); the service
  exposes it over HTTP; the UI's socket events call the same operations.
  The web Component holds no core/Repo access. Auth 0.1: login with an
  `api_key` credential; the session carries the presented key, forwarded
  on every call; each user sees only their own project's data.
- **Conclusion:** Specs locked (manage/web/service); the UI covers
  create/list/decide/revoke/close for agents, users, resources,
  connections, approvals using only manage operations. Deletes and
  attribute-editing need new core mutations — queue item CORE-001.
- **Depends on:** none
- **Next action:** Land the wired-through-API UI and the HTTP adapter
  evidence, then close out with the live walkthrough.
- **Implementation:**
  - [x] Author + lock the component specs (manage/web/service).
  - [x] Generate and build the components.
  - [x] Login (api_key → session), dashboard, approvals, connections pages.
  - [x] Create flows for agents, users, resources, connections.
- **Evidence:**
  - [ ] Approval queue operable over HTTP (decide an approval from the UI).
  - [ ] Live check: a non-owner cannot decide another user's queued
        connection approval; an approved user sees only their project's data.

Check the parent only after every required subtask and evidence item passes. Add the
release-visible outcome to `CHANGELOG.md`; Git preserves prior queue states.

<a id="adopt-002"></a>
### [ ] ADOPT-002 — Native Literate AI rewrite

- **Completion prerequisites:** none
- **Owner:** project architecture / Components / Flavors / skills / assets
- **Direction:** Execute
  [ADR 0002](../decisions/0002-native-literate-ai-rewrite.md) through the
  [native rewrite program](native-rewrite-program.md), preserving retained source
  authority until each boundary independently qualifies.
- **Next action:** Produce the evidence-linked boundary inventory for
  `components/legacy-project-wrapper/implementation`.
- **Evidence:** Phase 1.2 lift-and-shift identity `sha256:fc7e979ece58779118be73abb064ba4c5195830002800e05b7e17f229154004d`.

### [x] CORE-001 — Domain-level delete and edit mutations

- **Priority:** P1
- **Owner:** mycelium-core
- **Direction:** The admin UI must offer full CRUD for the domain primitives; deletion and attribute-editing do not exist in the core context today.
- **Conclusion:** Add trust-ruled mutations to Mycelium.Core: delete_agent (with rules for its sandbox rows and active connections), delete/edit resource, remove/edit user (un-approval semantics), edit agent name. Each mutation defines cascading cleanup in the component specification before generation.
- **Depends on:** none
- **Completion prerequisites:** none
- **Implementation:**
  - [x] Spec the new mutations in mycelium-core's component.md and interface; generate; wire the admin UI pages to them.
- **Evidence:**
  - [ ] Live check: deleting an agent with an active connection cascades per the specified rules; a non-owner cannot delete another user's agent.
