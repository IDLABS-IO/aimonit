# AiMonit — Engineering Guidelines

## Project and scope

AiMonit is a lightweight, local-first macOS AI workload monitor built with Swift, SwiftUI, Apple frameworks and Swift Package Manager. Prioritize correctness, privacy, simplicity, native performance and maintainability.

- Prefer the simplest reliable fix. Apply KISS, YAGNI and pragmatic DRY. Preserve unrelated behavior and the macOS 14 target. Avoid rewrites and dependencies without a concrete reason.
- Keep one package and one app module unless a justified change is approved. Group code by responsibility. Monitoring owns collection, each integration owns its transport and semantics, and features own presentation. Share demonstrated reuse only. Avoid speculative layers and empty directories.

## Swift and UI

- Follow Swift API naming and the checked-in formatter. Use descriptive names, value types, small enums, typed requests and responses, and explicit optional handling. Isolate JSON naming at the integration boundary. Justify any forced cast or unwrap.
- Write for human readers. Keep imports clean, separate logical steps with whitespace and use explicit control flow for complex expressions. Comment on intent and constraints rather than obvious steps.
- Use native controls, established colors and focused view sections. Keep collection and transport outside views. Avoid a custom component or view model per view. Preserve accessibility, English and French, both themes, preferences and menu bar behavior. Avoid decorative changes and fictitious metrics.

## UI/UX fidelity

- Treat approved product designs as the visual source of truth. Preserve the shared design tokens and native macOS behavior. Document intentional adaptations and missing references. Never silently simplify layouts or invent unavailable metrics.
- Add UI abstractions only for demonstrated reuse. Review visual changes independently of build correctness. Compare actual app screenshots with references in both appearances, at compact sizes and in both languages.

## Concurrency and performance

- Give long-lived tasks and observers explicit owners. Prefer structured concurrency, honor cancellation, serialize collection and reject stale results. Handle pause, resume, sleep and wake. Keep expensive work off the main actor.
- Synchronize only where needed. Keep compiler concurrency checks enabled. Any unchecked Sendable conformance requires a documented, reviewed safety argument.
- Bound history and caches. Avoid frequent shell calls, filesystem scans, polling and UI updates. Stop hidden UI work while keeping background monitoring alive. Benchmark sensitive changes under comparable conditions and report uncertainty.

## Measurement and integrations

- Document sources, units and coverage. Distinguish measured, reported, estimated, partial and unavailable values. Preserve real zeroes. Never invent metrics, hide gaps or present stale observations as current.
- Count a process once. Keep model memory separate from process footprints and local costs separate from remote infrastructure. Presence does not establish inference. Timing does not establish attribution. State token coverage and prevent duplicate usage.
- Use documented APIs with bounded timeouts, cancellation and backoff. Respect provider limitations. Require explicit consent before reading user data. Never intercept traffic, modify other apps’ configuration automatically, or install dependencies or models without approval.

## Privacy and security

- No mandatory backend or account. Require consent for telemetry. Use least privilege and read only necessary metadata. Leave unrelated files alone.
- Keep credentials out of code and logs. Use Keychain if secrets become necessary. Never persist prompts, conversations or tool arguments for usage monitoring.
- Privileged helpers, private system API dependencies and security-control changes require a separate technical decision.

## Working agreement

1. Before editing, read this file and the relevant code. Understand current behavior, verify uncertain assumptions and choose the smallest reliable change.
2. Follow existing conventions and fix root causes. Add deterministic regression tests for meaningful behavior and edge cases. Keep ordinary tests offline. Isolate mutable state and preferences per test, and stop tasks on every exit. Test conflicting integration metadata across sources and refreshes. Never weaken assertions, bypass CI or chase coverage at the expense of quality.
3. Use focused branches and small conventional commits. Separate mechanical formatting from behavior. Never commit secrets, generated binaries or private validation data.
4. Before delivery, review the entire diff, scan for sensitive data, and run the relevant checks in CONTRIBUTING.md, including Debug and Release. Check for regressions. Report actual results, assumptions, limitations and skipped native checks. Document uncertainty instead of claiming unverified functionality.
5. Obtain explicit authorization before pushing, merging, publishing or releasing.
