# Mycelium Web Admin 0.1.0

Public Elixir surface of capability `mycelium.mycelium-web`. Consumers SHALL
depend on this interface, not on generated file organization. The Hex package
name is `mycelium_web`; every public module lives inside the `Mycelium.Web`
namespace.

## Conventions

- This is a library Component: the consuming application owns supervision,
  configuration, and listening. Nothing in `Mycelium.Web` starts itself.
- The endpoint serves HTML and LiveView traffic only; JSON APIs are not part
  of this surface in 0.1.

## Exported modules and symbols

### `Mycelium.Web.Endpoint`

A `Phoenix.Endpoint` (Bandit adapter) with LiveView, session (signed cookie
store), and static-file plugs configured. The consuming application adds it
to its supervision tree. Configuration keys (all under
`config :mycelium_web, Mycelium.Web.Endpoint`):

- `url` — host/port binding for the admin UI; default port 4001.
- `http` — listener binding; the host defaults to all interfaces.
- `check_origin` — disabled in 0.1 (any origin may open the socket); the
  socket still requires the session cookie (SameSite=Lax, HttpOnly) and the
  LiveView CSRF token. Revisit before internet-facing hosting.
- `live_view` — LiveView signing salt is supplied by the Component; the
  consumer MAY override.
- `secret_key_base` — REQUIRED from the consumer; the endpoint refuses to
  start without it.

### `Mycelium.Web.Router`

Phoenix router exposing exactly:

- `GET /login` and `POST /login` — the api_key login form and handler.
- `POST /logout` — clears the session.
- `GET /` — dashboard LiveView.
- `GET /approvals` — approval-queue LiveView; `POST /approvals/:id/decide`
  is handled by the LiveView, not a controller route.
- `GET /connections` — connections LiveView (revoke handled in the
  LiveView).
- `GET /agents`, `GET /users`, `GET /resources` — read-only registry
  LiveViews.

All routes except `/login` sit in a `live_session` that requires an
authenticated approved user via an `on_mount` hook.

### `Mycelium.Web.Auth`

- `login/2` — `login(secret, repo)` resolves an `api_key` credential secret
  to an approved user: `{:ok, user}` or `{:error, :invalid}` (unapproved and
  unknown secrets return the same `:invalid`).
- `current_user/2` — `current_user(session, repo)` resolves the session's
  user id to an existing approved user: `{:ok, user}` or `{:error, :unauthenticated}`.
- `on_mount/4` — the LiveView `on_mount` hook enforcing the above; mounts
  the current user as `:current_user` or redirects to `/login`.

### LiveView modules

`Mycelium.Web.Live.{DashboardLive, ApprovalsLive, ConnectionsLive, AgentsLive,
UsersLive, ResourcesLive}` — each mounts from the current user's project
scope, exposes the actions its page names in the component specification
(decide, revoke), and refreshes on a fixed interval while connected.

### `Mycelium.Web.Live` (base)

`use Mycelium.Web.Live` wires the app layout and imports:

- `schedule_refresh/1` — schedules the next `:refresh` tick on connect.
- `changeset_message/1` — first human-readable message from a refused
  changeset.

## Non-goals for 0.1.0

JSON management endpoints, PubSub broadcasting, multi-project sessions, and
any gateway or tailcat interaction.
