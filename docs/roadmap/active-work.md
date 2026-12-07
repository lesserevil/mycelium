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

- **Owner:** mycelium-web / mycelium-service
- **Direction:** A web admin UI (user direction: Phoenix LiveView) so the
  domain is drivable by humans without `mix run -e`. New Component
  `mycelium-web` (namespace `Mycelium.Web`, Phoenix LiveView over a Bandit
  endpoint, no Node build chain); `mycelium-service` hosts and supervises the
  endpoint. Auth 0.1: login with an `api_key` credential → signed session
  cookie; approved users only; each user sees only their own project's data.
- **Conclusion:** Spec first (`components/mycelium-web/component.md`), then
  generate; mutations only through `Mycelium.Core` (core already enforces the
  destination-owner rule inside `decide_approval/3`); approvals and connection
  revocation are the 0.1 mutations; live updates via server-side refresh
  intervals, no PubSub.
- **Depends on:** none
- **Next action:** Author and lock the `mycelium-web` component specification,
  then amend the `mycelium-service` spec to host it.
- **Implementation:**
  - [ ] Author + lock `components/mycelium-web/component.md` and its interface.
  - [ ] Amend `mycelium-service` spec: host the web endpoint, drop the
        approval-UI non-goal.
  - [ ] Generate and build the component.
  - [ ] Login (api_key → session), dashboard, approvals, connections pages.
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
