# Contributing

Use Swift 6 and keep macOS 14 compatibility. Run `swift test` and `./build-app.sh`. Include deterministic tests for measurement changes and update both language files. Describe data sources, units and missing values in your pull request.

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
