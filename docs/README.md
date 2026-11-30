# Project guide

Mycelium is a project-level, multi-user sandbox manager for AI agents: it
provisions NVIDIA OpenShell sandboxes for agents and resources, connects them
over tailcat interconnects it brokers end to end, and centrally manages sandbox
configuration and trust. It is a host-side Elixir service backed by Postgres;
the OpenShell gateway owns sandboxing and isolation, and Mycelium is the only
component that talks to it.

Start with [getting started](user/getting-started.md) for installation and usage.
See [active work](roadmap/active-work.md) for current development status.

## Documentation map

- [Getting started](user/getting-started.md) — prerequisites, running the service
  and tests, the sandbox image, a live walkthrough.
- [Agent quick-start](user/agent-quickstart.md) — the same setup as a
  step-by-step procedure with expected outputs, for agents.
- [Active work](roadmap/active-work.md) — the durable work queue.
- [Decisions](decisions/) — architecture decision records.
- [Design traceability](architecture/design-traceability.md) — where authority
  lives and how the review marker is maintained.

## Development

This project is built with [Literate AI](https://github.com/jordanhubbard/literate-ai).
The [framework flow](user/framework-flow.md) explains the specification-led lifecycle,
and the [project map](user/project-layout.md) identifies the authority for a change.

```mermaid
flowchart LR
    Spec[Component specification] --> Plan[Resolved plan]
    Flavor[Selected Flavors] --> Plan
    Parent[Exact repository ancestor DAG] --> Plan
    Default[Removable +make preference] -.-> Plan
    Skill[Exact skills] --> Plan
    Plan --> Generate[Disposable source]
    Generate --> Verify[Validate, build, and test]
```

See [readable specifications](user/specifications.md),
[models and generation](user/models-and-generation.md),
[private test matrices](user/test-matrix.md),
[security](user/security.md), [skill boundaries](architecture/skills.md), and the
[authority learning loop](architecture/authority-learning-loop.md), the
[mission-specification map](architecture/mission-specification-composition.md), and the
[traceability rule](architecture/design-traceability.md) when those concerns apply.

Initialize from an organization or product repository with
`litai init PATH --from URL[#REVISION]`. Literate AI resolves every ancestor without
executing repository code, then records exact commits and inherited catalog provenance.
Use `litai update` to re-resolve that chain and `litai reparent URL|none` to review an
explicit parent change.

## Adoption decisions

- [Legacy project lift-and-shift decision](decisions/0001-legacy-project-lift-and-shift.md)
- [Native Literate AI rewrite decision](decisions/0002-native-literate-ai-rewrite.md)
- [agentOS is not Mycelium's foundation](decisions/0003-agentos-as-foundation.md)
