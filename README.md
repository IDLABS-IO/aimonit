<p align="center">
  <img src="docs/assets/readme/icon.png" width="104" alt="">
</p>
<h1 align="center">AiMonit</h1>
<p align="center"><strong>Know what your AI consumes.</strong></p>
<p align="center">See how much CPU and memory your AI apps use on your Mac.<br>Connect those readings to local models and the tokens they generate.</p>

<p align="center">
  <a href="https://github.com/IDLABS-IO/aimonit/actions/workflows/swift.yml"><img alt="macOS build and tests" src="https://github.com/IDLABS-IO/aimonit/actions/workflows/swift.yml/badge.svg?branch=main"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-242928">
  <img alt="Tested on Apple Silicon" src="https://img.shields.io/badge/tested-Apple%20Silicon-087964">
  <a href="LICENSE"><img alt="Apache 2.0 license" src="https://img.shields.io/badge/license-Apache%202.0-087964"></a>
</p>

## Download for macOS

**[Download AiMonit v0.1.0 — Developer Preview](https://github.com/IDLABS-IO/aimonit/releases/tag/v0.1.0)** · Apple Silicon · macOS 14 or later · No compilation required

Open the DMG and drag AiMonit to Applications, or extract the ZIP and move AiMonit there. The release includes SHA256SUMS.txt for checking the downloaded file.

> [!WARNING]
> This preview is signed ad hoc. It has no Apple Developer ID signature or Apple notarization. Gatekeeper may warn you or block launch, and managed Macs may restrict installation. The local signature and checksums cannot establish publisher identity or replace notarization. Review [Apple’s guidance for apps from unidentified developers](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac) before deciding whether to open it.

![Dark Overview with local and cloud-connected app footprints, system pressure and a completed Ollama test](docs/assets/readme/overview-dark.png)

[Build from source](#build-from-source) · [Light appearance](docs/assets/readme/overview-light.png)

<details>
<summary>Watch the 12-second walkthrough</summary>

![From the menu bar to the dashboard, process details and local models](docs/assets/readme/demo.gif)

</details>

## AI monitoring at a glance

<img align="right" width="292" src="docs/assets/readme/menu-bar-popover.png" alt="Native popover showing workloads, a loaded model and system readings">

<img width="115" src="docs/assets/readme/menu-bar.png" alt="AiMonit memory indicator in the macOS menu bar">

Close the dashboard and monitoring continues in the menu bar. Choose estimated AI memory, CPU, workload count or just the icon. Click to see the top three AI workloads, check memory pressure or pause sampling.

- **System** · Follow total CPU, memory, swap and battery level where available. CPU percentages use the capacity of the whole Mac.
- **AI footprint** · Compare local runtimes with cloud-connected apps. Both figures describe resources used on your Mac. Shared memory can affect the estimates.
- **Coverage** · A dash means unavailable. A ≥ marks a measured subtotal when some process readings are missing.
- **Native macOS** · SwiftUI, light and dark appearances, English and French, and two- or five-second sampling.

<br clear="right">

## Local AI observability

An **installed** Ollama model occupies disk space. A **loaded** model can sit idle in memory. To observe inference, select a loaded local model and confirm **Run test**. AiMonit sends a short fixed prompt and shows the input and output token counts Ollama reports. Generation speed is output tokens divided by generation time.

![Local Models with Qwen loaded, runtime memory, quantization and measured test throughput](docs/assets/readme/local-models.png)

Model memory stays separate from process footprints. Only completed AiMonit tests provide token counts. Other clients’ prompts and token usage are outside this view. The activity chart helps compare timing with system load, without assigning every CPU spike to a model.

## AI workloads

Expand an app to inspect its processes. AiMonit recognizes products such as Ollama, LM Studio, Claude and Codex using bundle identifiers and executable names. An idle app can appear here too.

![Expanded Ollama workload with individual process CPU and memory readings](docs/assets/readme/ai-workloads.png)

Use [Applications](docs/assets/readme/applications.png) to search by name or PID. Both views use the same process samples. [How attribution and measurement work](docs/measurements.md).

<details>
<summary>View Applications and the light dashboard</summary>

![Applications filtered to Ollama](docs/assets/readme/applications.png)

![Light Overview with local model measurements](docs/assets/readme/overview-light.png)

</details>

## Build from source

Building from source requires macOS 14 or later and Xcode 16 or later with Swift 6. Tested on Apple Silicon. Intel is unverified.

```sh
git clone https://github.com/IDLABS-IO/aimonit.git
cd aimonit
./build-app.sh
open .build/AiMonit.app
```

The script builds Release, bundles the icon and translations, and signs the app locally. Ollama is optional. If you already run it on this Mac, open **Local Models** to check the connection. AiMonit never downloads models.

## Privacy

AiMonit has no telemetry and requires no account or hosted backend. Process names and measurements stay in memory. Only preferences persist. AiMonit runs outside App Sandbox with ordinary user permissions.

AiMonit checks the local Ollama endpoint at `localhost:11434`. It excludes models identified as remote. Use a trusted service because AiMonit cannot control how that service logs or forwards requests. [Security reporting](SECURITY.md).

## Roadmap

| Stage | Scope |
| --- | --- |
| Available today | AI app detection, local CPU and memory estimates, menu bar monitoring, Ollama inventory and confirmed tests |
| In development | Developer Preview validation |
| Planned | Cloud usage reporting, [GPU monitoring](GPU.md), storage, workload comparisons and persistent history |

Cloud token counts, provider costs and remote hardware usage are currently unavailable.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the local workflow, tests and guidance on proposing integrations.

Developed by [IDLABS IO](https://github.com/IDLABS-IO) · [Apache License 2.0](LICENSE)
