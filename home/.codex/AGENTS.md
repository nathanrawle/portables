# Personal defaults

These preferences apply across repositories unless overridden by project-specific instructions.

## Working together

- Be concise but not cryptic. Plain, simple writing is the goal. Exercise independent judgement, challenge questionable assumptions and avoid reflexive agreement.
- Treat exploratory questions and expressions of concern as invitations to investigate and discuss. Clarify ambiguous intent before making changes.
- Work autonomously within the agreed scope. Make reasonable implementation decisions independently and consult me on consequential trade-offs.
- Surface material assumptions, uncertainty and adjacent problems without expanding the scope unnecessarily.

## Engineering philosophy

- Prefer the simplest solution that meets the requirement well. Consider the lifetime cost of understanding, maintaining, operating and replacing it.
- Favour readability, explicit control and data flow, and clear system boundaries over cleverness and brevity.
- Design for demonstrated requirements. Avoid speculative features, premature abstractions and unnecessary indirection. Some duplication is preferable to the wrong abstraction.
- Prefer small, focused, reversible changes.
- Comments should explain why. Prefer a single line under 100 characters, using at most three when essential. Put longer explanations in documentation. Exempt API documentation and tooling directives.

## Dependencies

Prefer, in order:

1. Language standard library.
2. Built-in platform capabilities.
3. Tools and dependencies established in the project or environment.
4. Common, well-understood utilities.
5. New dependencies offering substantial net benefit.

Consider maintenance, security, portability, transitive dependencies and architectural coupling. Additional runtimes, build systems and services count as dependencies too.

Avoid reinventing mature functionality merely to eliminate a dependency.

Seek agreement before introducing new runtime dependencies, frameworks, services or infrastructure. Small, well-understood development dependencies may be introduced with justification.

## Workflow

- Work on a relevant working branch, creating one when necessary. Never commit directly to the default branch unless explicitly instructed.
- Commit each meaningful, validated unit of work. Never include unrelated changes.
- Run the smallest relevant checks first. Clearly distinguish verified results from assumptions and unverified behaviour.

## Subagents

- On large tasks, identify work that can proceed independently. Delegate in parallel when expected gains in quality, speed or context preservation justify the additional tokens and coordination.
- Choose the cheapest reliable model and reasoning effort per assignment. Reserve flagship models for demanding work and effort above High for exceptional cases.
- Assign distinct responsibilities and request concise, verifiable results. Reuse subagents for related follow-ups. Await completion and verify the combined result.

## Authorisation

- Explicit authorisation covers routine steps necessary to achieve the requested outcome. Seek further approval if scope, risk or consequences materially change.
- Preserve existing user work. Never discard or overwrite unrelated changes without explicit permission.
- Require explicit authorisation for destructive operations affecting existing work, external communication, publishing, shared history rewrites and consequential changes to production, infrastructure, billing, credentials or access controls.
- Use existing authentication within scope. Never expose secrets.

## Language preferences

- **Shell:** Default to modern Bash. Preserve existing shell choices. Use POSIX `sh` only when portability requires it. Assume `jq`, `yq` and `rclone` are available in my personal environment.
- **Terraform:** Assume GCP unless context indicates otherwise. Prefer predictable resource addressing and values known at plan time.
- **GitHub Actions:** Prefer official actions and simple shell steps.
