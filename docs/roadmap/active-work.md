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

### [x] CONN-001 — Connection ports over tailcat

- **Owner:** mycelium-orchestration / mycelium-service
- **Direction:** Turn the stdio-pipe tunnels of 0.1 into usable service
  connections: a resource sandbox serves a port (`tailcat serve <port>`), the
  agent's supervisor forwards it (`tailcat <addr> <port>`), and the connection
  row records the port so the desired state carries it.
- **Conclusion:** Landed and proven live. The connection row records an
  optional destination service port (1–65535, nil keeps the 0.1 stdio-pipe
  behavior); the port rides in both desired-state assignments; the reference
  supervisor serves it (`tailcat serve <port>`) and forwards it (a local
  listener bridged per-connection into a `tailcat <addr> <port>` client —
  tailcat's client mode is stdin/stdout, so the bridge needs socat, now in
  the image). Two tunnel-path defects the live proof exposed were fixed at
  their owners: the sandbox policy never allowed the DERP relay data path
  (relay addresses come back as raw IPs, so they are now allowlisted by IP
  in the reference policy), and pending_assignments dropped the serve
  assignment once custody was recorded, so the supervisor tore its own
  listener down right after check-in — the serve assignment now persists
  while the connection is active. Boundary: DERP relay IPs are pinned in
  the reference policy (observed from the tailcat.dev derpmap; they can
  change upstream); tunnels are DERP-relayed only.
- **Depends on:** none (0.1 stdio tunnels are live end to end)
- **Implementation:**
  - [x] Extend the connection schema and desired-state payloads with the port.
  - [x] Extend the reference supervisor to serve/forward ports.
  - [x] Prove a real protocol (postgres) through the tunnel.
- **Evidence:**
  - [x] Live end-to-end test on the real gateway: connection 335 (port
        5432) against the pg-demo image variant; the resource sandbox's
        `tailcat serve 5432` checked in its address, the agent's desired
        state carried `{"address":"tc…","port":5432,"role":"dial"}`, and a
        postgres startup packet sent from the agent sandbox (socat bridge →
        tailcat → DERP → serve → local postgres) received PostgreSQL's
        AuthenticationOk (`R \0 \0 \0 \b \0`) back through the tunnel.

### [x] AGENT-002 — Agent↔agent connections and the approval flow

- **Owner:** mycelium-core / mycelium-orchestration
- **Direction:** Wire the trust model's agent→agent path end to end: same-owner
  auto-approval, cross-user approval by the destination agent's owner, and the
  resulting serve/dial assignments.
- **Conclusion:** State the evidence-backed implementation boundary.
- **Depends on:** none
- **Implementation:**
  - [x] Approval surface for pending cross-user connections (the manage
        approvals.list/decide surface under the destination-owner rule —
        existed in specs and code; proven live, see evidence).
  - [x] Desired-state and custody for agent↔agent pairs (orchestration's
        assignment computation is destination-type-generic; now covered by the
        new agent-to-agent handshake test in orchestration_test.exs).
- **Evidence:**
  - [x] Live test over the running service's HTTP API: alice→bob cross-user
        connection queued (202); alice's decide refused (422 "must be the
        destination agent's owner"); bob's approve (200) activated the
        connection; the same-owner a1→a1b connection was 201 auto-active.

### [x] API-003 — User-facing management surface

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
- **Next action:** closed — evidence below.
- **Implementation:**
  - [x] Author + lock the component specs (manage/web/service).
  - [x] Generate and build the components.
  - [x] Login (api_key → session), dashboard, approvals, connections pages.
  - [x] Create flows for agents, users, resources, connections.
  - [x] Defect (found live): manage id-taking operations accept only integer
        ids, so approvals.decide (and every other path-param operation) 404s
        over HTTP while the UI socket path works. Fixed in the manage
        capability (ids accept integer or decimal string; interface + tests
        updated; manage 14 / service 12 tests green) — the HTTP adapter stays
        a pure forwarder.
  - [x] Defect (found live): gateway sandbox names (`mycelium-resource-<id>`)
        exceed the gateway's 19-character name limit once ids reach two
        digits, failing ensure_sandbox. Namespace shortened to
        `mycelium-<a|r>-<id>` in mycelium-orchestration; docs and demo script
        updated; live walkthrough completed with the new names.
- **Evidence:**
  - [x] Approval queue operable over HTTP (decide an approval from the UI):
        approval 184 decided over HTTP by the destination owner (200 →
        connection active); approval 185 decided by clicking Approve in the
        admin UI as bob ("Approval decided."; connection 316 active, confirmed
        over HTTP).
  - [x] Live check: a non-owner cannot decide another user's queued
        connection approval; an approved user sees only their project's data —
        alice (wrong owner) → 422 "must be the destination agent's owner";
        carol (other project) → 404 and empty agents.list.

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
  - [x] Live check against the running service (project demo, via the
        manage HTTP API): alice deleting bob's agent and bob deleting
        alice's were both refused (422 "must be deleted or renamed by its
        owner"); deleting an agent with active connections was refused
        ("revoke or close them first"); after closing them, the owner's
        delete succeeded and the cascade was confirmed in the database —
        agent row and its closed connection rows gone, the unrelated
        active connection untouched.
