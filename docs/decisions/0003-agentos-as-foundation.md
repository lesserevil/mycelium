# ADR 0003: agentOS Is Not Mycelium's Foundation (Revisit as a
# Compute Driver)

- Status: Accepted
- Date: 2026-11-30
- Decision owners: project maintainers
- Evaluated: [jordanhubbard/agentos](https://github.com/jordanhubbard/agentos)
  (seL4-microkernel agent platform, BSD-2-Clause, v0.3.x)

## Context

Mycelium needed a foundation evaluated: should it be built upon agentOS rather
than upon OpenShell? agentOS is a bootable, capability-secured isolation
platform on the seL4 microkernel: driver protection domains own device frames
and IRQs, virtualizer PDs multiplex them, and Linux/FreeBSD guests run against
emulated virtio devices. Native agents are clients of the virtualizers and are
explicitly not part of the trusted computing base. Guest I/O (virtio-net, blk,
console) is guest-proven on QEMU AArch64; x86_64 guest execution, snapshot and
restore, and the agent-facing services (CapStore, MsgBus, ToolSvc, ModelSvc)
are roadmap or museum status.

Mycelium's actual problems are management-layer problems: multi-user trust
(approved users, implicit agent trust, cross-user approval), resource
brokerage under policy, desired-state convergence, and interconnect custody.
It deliberately does not own sandboxing: the OpenShell gateway's compute driver
(Docker, Podman, MicroVM, Kubernetes) is the runtime, and Mycelium talks to it
only through the gRPC SDK.

## Decision

Do not build Mycelium upon agentOS. Keep OpenShell as the sandbox boundary and
agentOS out of the architecture for 0.1.

Reasons:

1. **agentOS and OpenShell occupy the same layer.** Both are isolation
   substrates. Building Mycelium "upon agentOS" would mean replacing OpenShell
   — forfeiting the policy engine (mediated egress, image-embedded policies),
   sandbox lifecycle, SSH/exec surface, and mTLS gateway that Mycelium's
   check-in/poll design already depends on, none of which agentOS provides
   today.
2. **Mycelium's problems are above the substrate.** agentOS solves device
   ownership and TCB minimization; it solves none of the trust, brokerage, or
   desired-state problems Mycelium exists for.
3. **Maturity gap.** agentOS is guest-proven only for virtio net/blk/console on
   QEMU AArch64; its agent-facing services are host models. Mycelium's runtime
   requirement is boring, boring containment on commodity hosts, which the
   Docker driver already provides.
4. **The runtime boundary already pays off.** Because Mycelium never owns the
   compute driver, a future OpenShell compute driver backed by agentOS (or any
   stronger substrate) would strengthen Mycelium's isolation with zero Mycelium
   changes. That is the correct integration point.

The ecosystems share an author and a philosophy (specification-led
development, agents never trusted by default), which makes a future vertical
composition — literate-ai for development, OpenShell/agentOS for isolation,
Mycelium for multi-user management — natural, but composition is not
dependency.

## Consequences

- Mycelium remains built on OpenShell; no agentOS dependency is added.
- Revisit this decision when agentOS ships x86_64 guest execution, working
  agent-facing services, or an OpenShell compute driver — whichever comes
  first.
- The runtime-independence invariant (Mycelium never touches the compute
  driver) is now a recorded constraint; future specs must not violate it.
