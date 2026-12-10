# Mycelium Manage API 0.1.0

Public Elixir surface of capability `mycelium.mycelium-manage`. Consumers
SHALL depend on this interface, not on generated file organization. The
Hex package name is `mycelium_manage`; every public module lives inside
the `Mycelium.Manage` namespace.

This interface is the complete, documented list of ways user-facing
clients change or read application state. There are no other entry
points, and transports (HTTP adapters, UI sockets) SHALL expose exactly
these operations — nothing more.

## Conventions

- Persistence is Ecto over PostgreSQL; the consuming application owns the
  Repo's supervision and configuration (the service does).
- All mutations go through `Mycelium.Core` — the trust rules apply exactly
  once, inside the domain, with the resolved actor passed as the acting
  user.

## Entry point

`Mycelium.Manage.call(api_key, operation, params)`

- `api_key` — binary credential secret. For `"session.resolve"` the
  credential is in `params["secret"]` instead and this argument is
  ignored (pass `nil`).
- `operation` — one of the strings below. Unknown operations return
  `:invalid`.
- `params` — string-keyed map. Identifier params (`id`, `source_id`, destination
  `id`) accept an integer or a decimal string — HTTP path segments are strings,
  and the capability owns that normalization so every transport forwards
  unchanged.
- Returns `{:ok, string_keyed_map}` or
  `{:error, %{code: :unauthorized | :not_found | :refused | :invalid,
  message: binary}}`.

Error semantics: `:unauthorized` — unknown key or unapproved owner
(indistinguishable); `:not_found` — an identifier outside the actor's
project or unknown; `:refused` — the core mutation rejected the change
(message comes from core's changeset); `:invalid` — malformed params or
unknown operation.

## Operations

| Operation | Params | Success result |
| --- | --- | --- |
| `session.resolve` | `secret` (api_key secret) | `{"user": {"id", "forge_login", "project_id"}}` — only for approved users; otherwise `:unauthorized` |
| `summary.get` | — | `{"counts": {"users", "users_approved", "agents", "resources", "connections_active", "approvals_pending"}}` |
| `agents.list` | — | `{"agents": [{"id", "name", "is_main", "owner", "gateway_sandbox_name", "gateway_state"}]}` |
| `agents.create` | `name` | `{"agent": {"id", "name"}, "outcome": "created"}`; actor becomes the owner |
| `agents.update` | `id`, `name` | `{"agent": {"id", "name"}, "outcome": "updated"}` — owner-only |
| `agents.delete` | `id` | `{"ok": true}` — owner-only; refuses active connections; cascades sandbox row, non-active connections, and pending approvals referencing them |
| `users.list` | — | `{"users": [{"id", "forge_login", "approved", "inserted_at"}]}` |
| `users.create` | `forge_login` | `{"user": {"id", "forge_login"}, "outcome": "created"}`; actor is the approving user |
| `users.update` | `id`, `forge_login` | `{"user": {"id", "forge_login"}, "outcome": "updated"}` |
| `users.delete` | `id` | `{"ok": true}` — refuses targets who own agents, who are a pending cross-user decision target, or who are the project's last approved user; credentials cascade |
| `resources.list` | — | `{"resources": [{"id", "name", "kind", "protocol", "created_via", "gateway_sandbox_name"}]}` |
| `resources.create` | `name`, `kind`, `protocol`, `image`, `agent_id` | policy-allowed: `{"resource": {"id", "name"}, "outcome": "policy_auto"}`; outside policy: `{"approval_id", "outcome": "queued"}` |
| `resources.update` | `id`, `name`, `kind`, `protocol` | `{"resource": {"id", "name"}, "outcome": "updated"}` |
| `resources.delete` | `id` | `{"ok": true}` — refuses active connections; cascades like agents.delete |
| `connections.list` | — | `{"connections": [{"id", "source", "destination_type", "destination_id", "protocol", "port", "state", "tailcat"}]}` |
| `connections.create` | `source_id`, `destination` (`{"type": "agent"\|"resource", "id"}`), `protocol`, optional `port` (1–65535) | auto: `{"connection": {"id", "state"}, "outcome": "auto"}`; cross-owner: `{"approval_id", "outcome": "queued"}` |
| `connections.state` | `id`, `state` (`"revoked"` \| `"closed"`) | `{"connection": {"id", "state"}}` — active connections only |
| `connections.delete` | `id` | `{"ok": true}` — refuses active connections; deletes a pending approval referencing the connection |
| `approvals.list` | — | `{"approvals": [{"id", "kind", "payload", "status", "summary", "decided_by", "decided_at", "inserted_at"}]}` — pending first |
| `approvals.decide` | `id`, `decision` (`"approve"` \| `"deny"`) | `{"ok": true}` — core enforces the destination-owner rule for `connect_agents` |

## Non-goals for 0.1.0

Transport concerns (HTTP, JSON encoding, sessions, cookies — adapters own
those); project management; credential management beyond reading api_keys
for authentication; anything touching the OpenShell gateway or tailcat.
