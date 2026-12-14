# Changelog

## Unreleased

- Full CRUD in the admin surface: trust-ruled delete/rename for agents,
  users, and resources and delete for connections, proven live including
  the ownership and active-connection protections and the cascade rules.

- Connection ports (CONN-001): a connection can carry a destination service
  port; the reference supervisor serves it (`tailcat serve <port>`) and
  forwards it through a local listener bridged into `tailcat <addr> <port>`,
  and a real postgres protocol exchange crossed the tunnel live on the
  gateway. The same pass fixed two latent tunnel-path defects: the sandbox
  policy now allows the DERP relay data path (raw relay IPs from the
  tailcat.dev derpmap), and the serve assignment persists while a connection
  is active so the supervisor no longer tears down its own checked-in
  listener. The agent↔resource and agent↔agent handshakes, the approval
  flow, and the walkthrough are proven live.

- Fixed live-found defects in the management surface: manage id params now
  accept decimal strings (HTTP path params) so every id-taking operation works
  over HTTP, and gateway sandbox names were shortened to
  `mycelium-<a|r>-<id>` to fit the gateway's 19-character limit.
- Proven live: the cross-user approval flow (queue → wrong-owner refusal →
  destination-owner approval → active connection, over HTTP and from the admin
  UI), same-owner auto-activation, project scoping, and the agent↔resource
  walkthrough handshake on a real gateway.

- Agent-and-container sandbox manager on NVIDIA OpenShell: gRPC SDK for the
  gateway (mTLS), Postgres domain with the trust rules (approved users, implicit
  agent trust, policy-gated resources, cross-user agent approval), orchestration
  with desired-state serve/dial assignments, and the running service hosting the
  supervisor check-in/poll endpoint, agent provisioning, and the reference
  supervisor sandbox image.
- Proven live end to end: sandboxes provisioned on a real gateway from the
  supervisor-bearing image, in-sandbox supervisors checking in real tailcat
  listener addresses through mediated egress, and matching dial assignments
  served to the agent side.
- Initialized the project with Literate AI's specification-led lifecycle and durable
  user-directed work queue.
