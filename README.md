# AiMonit

**Know what your AI consumes.** A native macOS monitor for the resources AI applications use on your Mac.

AiMonit detects running workloads and estimates their local CPU and memory use. Detection alone cannot tell you whether an app is running inference.

## Install from source

Requires macOS 14 or later and Xcode 16 or later with Swift 6. Developed on Apple Silicon. Intel is untested.

```sh
./build-app.sh
open .build/AiMonit.app
```

The script creates a locally signed app. Copy it to Applications if desired. There is no notarized release yet.

## Features

- Overview plots the latest 90 CPU and memory samples. Open AI Workloads to expand detected products and inspect their processes. Applications groups by app path and offers a searchable raw PID table.
- Use the menu bar for a quick summary, battery level where available and shared pause/resume controls. Settings offers 2 or 5 second sampling and a choice of memory, CPU, count or icon.
- Choose system, light or dark appearance. English and French are included. Closing the window keeps monitoring active. Quit with ⌘Q.

## Measurements and limitations

Global CPU uses changes in Mach host busy and idle ticks. Per-process CPU divides changes in user and system time by elapsed Mach ticks and logical CPU count. One fully occupied core on a 12-core machine contributes about 8.3%. First samples and changed process identities have no CPU delta.

System memory is physical memory less free and inactive pages. This working estimate can differ from Activity Monitor and does not indicate pressure. The AI estimate sums available process physical footprints. Shared allocations and inaccessible processes can skew it in either direction. A dash indicates missing data. Global and AI figures are independent.

Swap comes from `vm.swapusage`. Pressure is the last event from Dispatch since monitoring started or resumed. Until the first event it stays unavailable. Pausing freezes readings. A new baseline starts on resume, wake and interval changes.

### Process ownership

Each PID is sampled once per pass. The reader checks process start time before and after ownership lookup to reject stale identities. It caches the owner by PID, start time and process name while the process remains in the sample. Bundle metadata is carried over for live bundles and the native icon cache holds at most 96 entries.

The outer application bundle owns nested helpers, including reparented renderers and GPU processes. We use bundle identifiers for known hosts, including `com.openai.codex` even if the app is named ChatGPT. Applications and AI Workloads use the same product name. The host path is available on hover. macOS code-signing clones are resolved through the running application’s registered URL. A parent PID alone cannot establish ownership of an external command. Unresolved helpers remain in the process list. Named app and standalone executable matches are heuristics. Bundle IDs are not verified code signatures. A same-name exec without a PID change can leave cached ownership stale.

A process contributes to at most one AI group. Shared memory can still count toward multiple physical footprints. Embedded non-AI work also contributes. The two pages are different views of the same counters and must not be summed.

The registry includes Ollama, LM Studio, Claude, Claude Code, Codex, ChatGPT, Cursor, Windsurf, Jan, GPT4All, Open WebUI and selected MLX and llama.cpp commands. Names can collide or be truncated. Interpreted programs may appear as Python. Groups represent detected products, including idle apps. Cloud and hybrid totals reflect only their local processes.

## Known limitations

- No runtime or provider integration, loaded-model inventory, inference tracking, token counts, costs or remote resource measurements.
- GPU utilization is unavailable. GPU helper processes can still contribute local CPU and memory.
- History stays in memory and resets on resume, wake and interval changes. Rendering charts can temporarily increase the monitor’s own memory use.
- The deployment target is macOS 14. Runtime validation was on a newer Apple Silicon Mac. Direct menu bar click-through and Finder and Dock icon presentation still need manual verification.

## Privacy

No account, network requests, telemetry, privileged helper, log inspection or persistent measurements. Process names and counters stay in memory. Only preferences persist. This local build runs outside App Sandbox to allow process enumeration with ordinary user permissions. Sandbox compatibility and distribution still need evaluation.

## Development

Open Package.swift in Xcode or use `swift run` and `swift test`. See [contribution notes](CONTRIBUTING.md) for manual checks. Apache-2.0.
