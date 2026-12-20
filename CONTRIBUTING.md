# Contributing

Start with [the engineering guidelines](AGENTS.md). Use Swift 6 with the macOS 14 deployment target. For reproducible formatting use Xcode 26.5 with the bundled swift-format 6.3.0. Check with `swift format --version`. No additional linter or package installation is required.

## Local workflow

Run from the repository root.

```sh
swift format format --in-place --recursive Sources Tests Tools Package.swift
swift format lint --strict --recursive Sources Tests Tools Package.swift
swift test
swift test -c release
./build-app.sh
open .build/AiMonit.app
```

The first command edits files. Skip it to check formatting only. Tests build the app in the selected configuration and use fixtures. Use `swift build -c release` for the executable alone. The bundle script builds Release, includes both languages and the generated icon, then signs locally and verifies the result. A macOS 14 target does not establish testing on macOS 14.

## Proposing a change

- Put native screens in `Sources/AiMonit/Features`, sampling and ownership in `Monitoring`, and runtime code under `Integrations`. Keep both localizations current. Add regression cases under `Tests/AiMonitTests`.
- Propose integrations in an issue first. Describe the documented interface, data and consent boundaries, units, gaps, duplicate prevention, polling cost and offline fixtures.
- Report bugs with the revision, macOS version, reproduction steps and expected and actual behavior. Redact personal data. Follow [SECURITY.md](SECURITY.md) for private reports.
- Open a focused pull request against main. Explain the behavior change and checks run. Identify untested hardware and include sanitized UI evidence where useful. Keep benchmarks and raw captures local.

## Manual checks

1. Launch the packaged app in English and French, in light and dark mode. Check keyboard navigation and VoiceOver labels.
2. Open the menu bar panel. Pause there and verify that the window timestamp stays frozen for two intervals. Resume in the window. CPU should wait for a fresh pair of readings.
3. Close the window and reopen from the panel. Check each indicator and both intervals. Sleep and wake the Mac while running and while paused.
4. Launch and quit a supported app. Check helper grouping against Applications and verify the empty state when all recognized apps exit.
5. Compare CPU against Activity Monitor after normalizing for core count. Profile the Release build with Instruments for at least 30 minutes with the window closed and open. Record OS, hardware, sampling interval and memory trend.

## Repeatable measurements

Build with `./build-app.sh` and launch a single copy. Run the sampler separately.

```sh
swiftc -O Tools/Benchmark.swift -o .build/benchmark
.build/benchmark "$(pgrep -x AiMonit)" 1800 > .build/benchmark.csv
```

The CSV records cumulative CPU as a percentage of the whole machine, sampled physical footprint in bytes, elapsed time and raw CPU ticks. The first CPU row is the baseline. The tool exits on process loss or PID reuse. Compare steady-state ranges as well as endpoints. Rendering can produce large transient allocations. Check window visibility independently before interpreting a background test. Keep screenshots and local traces out of public commits unless reviewed for private information.

## Checking a live Ollama service

Use a trusted local installation with an existing disposable model. Compare Local Models with `ollama list` and `ollama ps`. Check installed-only and loaded states, missing fields, context capacity versus active context, and details. Confirm another client's generation produces no AiMonit token session.

Cancel each confirmation first. Run one confirmed test and compare the final response fields in the debugger with the displayed counts, prompt and generation times, and output tokens per second. Check the highlighted request interval. Pause during a second test and check that late responses do not update the display. Cancellation cannot guarantee server-side termination. Resume and verify a fresh baseline. With no other users of the model, confirm unload and verify it leaves the loaded list while remaining installed. Check recovery after a service interruption and compare connected background overhead with the offline run.
