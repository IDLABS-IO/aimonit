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

## Local Models

AiMonit checks an existing Ollama service at `http://localhost:11434`. It never installs Ollama, pulls models or edits configuration. Monitoring works without it.

- [Loaded models](https://docs.ollama.com/api/ps) are checked about every five seconds. Failed checks back off to 10, 20, 40, 80 and then 120 seconds. Refresh retries immediately. An unavailable inventory shows a dash. An empty successful response means zero loaded models.
- [Version](https://docs.ollama.com/api-reference/get-version) and [installed models](https://docs.ollama.com/api/tags) refresh on connection, on manual refresh and about once a minute while connected. Disk size, loaded size and VRAM describe different quantities. None is added to the process estimate. Parameter size, quantization and context depend on the response. [Model details](https://docs.ollama.com/api-reference/show-model-details) can supply architecture and context capacity, which can differ from the active context.
- A loaded model can be idle. After confirmation, AiMonit can [unload](https://github.com/ollama/ollama/blob/main/docs/api.md) a loaded model with an empty prompt and zero keep-alive. This can affect other clients. The separate confirmed [generation test](https://docs.ollama.com/api/generate) checks model metadata and sends “Count from one to five.” with streaming off and a 16-token prediction limit. A model may expire between checks.
- Only completed AiMonit tests provide [reported usage](https://docs.ollama.com/api/usage). Input and output counts reflect prompt evaluation and generation. Caching can affect prompt evaluation. Output tokens per second use output count divided by positive generation time converted from nanoseconds. Prompt evaluation time is separate. Polling reveals no token history for other clients.
- The chart compares global CPU, system memory and estimated AI process memory as percentages. Load and unload markers indicate changes between polls, so brief transitions can be missed. Shading covers the observed request including overhead. Overlap does not establish which model caused a resource change. History retains up to 90 resource samples, 48 model events and 24 test sessions.

## Measurements and limitations

Global CPU uses changes in Mach host busy and idle ticks. Per-process CPU divides changes in user and system time by elapsed Mach ticks and logical CPU count. One fully occupied core on a 12-core machine contributes about 8.3%. First samples, changed identities, counter resets and invalid intervals have no CPU delta. Process readings outside the whole-machine range are discarded. CPU is averaged over the actual interval between passes.

System memory is physical memory less free and inactive pages. This working estimate can differ from Activity Monitor and does not indicate pressure. The AI estimate sums available process physical footprints. Shared allocations and inaccessible processes can skew it in either direction. A dash indicates missing data. A ≥ prefix marks a subtotal of measured processes. Coverage warnings also flag incomplete process enumeration or missing memory readings. The chart skips incomplete AI subtotals and expands above 100% if overlapping footprints exceed physical memory. Global and AI figures are independent.

Swap comes from `vm.swapusage`. At startup and resume, AiMonit checks the optional [XNU pressure flag](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_memorystatus_notify.c) through sysctl. If restricted or unrecognized, pressure stays unavailable until a Dispatch event arrives. Elevated and critical pressure use an amber warning. Pausing freezes readings. A new baseline starts on resume, wake and interval changes.

### Process ownership

Each PID is sampled once per pass. The reader checks process start time before and after ownership lookup to reject stale identities. It caches the owner by PID, start time and process name while the process remains in the sample. Bundle metadata is carried over for live bundles and the native icon cache holds at most 96 entries.

The outer application bundle owns nested helpers, including reparented renderers and GPU processes. We use bundle identifiers for known hosts, including `com.openai.codex` even if the app is named ChatGPT. Applications and AI Workloads use the same product name. The host path is available on hover. macOS code-signing clones are resolved through the running application’s registered URL. A parent PID alone cannot establish ownership of an external command. Unresolved helpers remain in the process list. Named app and standalone executable matches are heuristics. Bundle IDs are not verified code signatures. A same-name exec without a PID change can leave cached ownership stale.

A process contributes to at most one AI group. Shared memory can still count toward multiple physical footprints. Embedded non-AI work also contributes. The two pages are different views of the same counters and must not be summed.

The registry includes Ollama, LM Studio, Claude, Claude Code, Codex, ChatGPT, Cursor, Windsurf, Jan, GPT4All, Open WebUI and selected MLX and llama.cpp commands. Names can collide or be truncated. Interpreted programs may appear as Python. Groups represent detected products, including idle apps. Cloud and hybrid totals reflect only their local processes.

## Known limitations

- Ollama is the only supported runtime. No cloud usage, costs or remote resource measurements. Live generation has been checked with a small local Qwen model. Detection of a stopped installation is best effort. A custom installation outside Launch Services and common paths may be missed.
- GPU utilization is unavailable. See the [GPU feasibility study](GPU.md). GPU helper processes can still contribute local CPU and memory.
- Resource samples restart on resume, wake and interval changes. Completed tests and model events remain in bounded memory until quit. The first loaded inventory after a gap establishes a fresh baseline. Rendering charts can temporarily increase the monitor’s own memory use.
- The deployment target is macOS 14. Runtime validation was on a newer Apple Silicon Mac. Native control tests exercised the popover and window reopening. Physical click-through and icon appearance directly in Finder and the Dock still need visual confirmation.

## Privacy

The optional download link opens the Ollama site in your browser. The only app network requests are to the local Ollama endpoint, using an ephemeral session with redirects rejected. Model actions send the selected name and generation tests use a fixed prompt. AiMonit excludes names marked remote by either inventory or model details. Both testing and unloading recheck model details and the current loaded list. Tests additionally require architecture metadata. Use a trusted local service because AiMonit cannot control its forwarding or logging. No account, telemetry, privileged helper, traffic interception or persistent measurements. Process names and counters stay in memory. Only preferences persist. This local build runs outside App Sandbox to allow process enumeration with ordinary user permissions. Sandbox compatibility and distribution still need evaluation.

## Development

Open Package.swift in Xcode or use `swift run` and `swift test`. See [contribution notes](CONTRIBUTING.md) for formatting, automated checks and manual validation. Apache-2.0.
