# Changelog

## Unreleased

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
