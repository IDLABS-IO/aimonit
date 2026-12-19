import Foundation
import Testing
import os

@testable import AiMonit

@Test func cpuDeltas() {
  let a = CPUTicks(busy: 4, idle: 5)
  #expect(CPUTicks(busy: 5, idle: 8).utilization(since: a) == 0.25)
  #expect(a.utilization(since: a) == nil)
  #expect(CPUTicks(busy: 3, idle: 6).utilization(since: a) == nil)
}

@Test func memory() {
  #expect(SystemSnapshot.usage(total: 100, free: 10, inactive: 30) == 60)
  #expect(SystemSnapshot.usage(total: 10, free: 1, inactive: 10) == nil)
}

private func row(_ pid: Int32, _ name: String, start: UInt64 = 1, time: UInt64 = 10)
  -> ProcessSample
{
  ProcessSample(
    id: ProcessIdentity(pid: pid, started: start), name: name, memory: pid == 1 ? 50 : nil,
    time: time,
    standalone: true)
}

@Test func normalizationAndReuse() {
  let current = row(1, "Cursor", time: 20)
  let old = row(1, "Cursor")
  #expect(current.utilization(previous: old, elapsed: 10, cores: 4) == 0.25)
  #expect(current.utilization(previous: old, elapsed: 0, cores: 4) == nil)
  #expect(current.utilization(previous: row(1, "Cursor", start: 2), elapsed: 10, cores: 4) == nil)
}

@Test func grouping() {
  var gpu = row(2, "Cursor Helper (GPU)")
  gpu.owner = ProcessOwner(
    path: "/Applications/Cursor.app", identifier: "com.todesktop.230313mzl4w4u92")
  let groups = [
    row(1, "Cursor"), gpu, row(3, "Cursorial"), row(4, "ollama"),
  ].groups
  #expect(groups.count == 2)
  #expect(groups.first?.rows.count == 2)
  #expect(groups.first?.memory == 50)
  #expect(groups.last?.memory == nil)
  #expect(groups.last?.id.kind == .local)
  #expect(WorkloadSignature.match("claude")?.name == "Claude Code")
}

@Test @MainActor func pauseAndWake() async throws {
  let preferences = try TestPreferences()
  defer { preferences.clear() }
  let monitor = Monitor(
    defaults: preferences.defaults, client: OllamaClient { _ in throw OllamaFailure.offline }
  ) { _ in
    SystemSnapshot(
      ticks: nil, cpu: nil, total: 0, used: nil, instant: 0, rows: [], groups: [], missing: 0)
  }
  defer { monitor.sleep(true) }
  monitor.restart()
  try await waitUntil { monitor.sample != nil }
  let date = try #require(monitor.sample?.date)
  monitor.toggle()
  monitor.sleep(true)
  monitor.sleep(false)
  #expect(monitor.sample?.date == date)
  monitor.toggle()
  #expect(monitor.sample == nil)
  try await waitUntil { monitor.sample != nil }
  #expect(monitor.sample?.date != date)
  monitor.toggle()
}

@Test func runtimeAliases() {
  #expect(WorkloadSignature.match("llama-server")?.name == "llama.cpp")
  #expect(WorkloadSignature.match("mlx_lm.server")?.kind == .local)
  #expect(WorkloadSignature.match("Claude")?.name == "Claude")
  #expect(WorkloadSignature.match("python") == nil)
  #expect([ProcessSample]().sum(\.memory).value == nil)
}

@Test func nestedElectronOwnership() throws {
  let path =
    "/Applications/ChatGPT.app/Contents/Frameworks/Codex.framework/Helpers/Codex (Aperitif Renderer).app/Contents/MacOS/Codex (Aperitif Renderer)"
  let root = try #require(ProcessOwner.root(path))
  #expect(root == "/Applications/ChatGPT.app")
  let owner = ProcessOwner(path: root, identifier: "com.openai.codex")
  let rows = [
    "ChatGPT", "Codex (Aperitif Renderer)", "Codex (Aperitif)", "Codex Helper (GPU)", "codex",
  ].enumerated().map { index, name in
    ProcessSample(
      id: ProcessIdentity(pid: Int32(index + 1), started: 42), name: name, memory: 100, time: 0,
      cpu: 0.01,
      owner: owner)
  }
  let groups = rows.groups
  #expect(groups.count == 1)
  #expect(groups.first?.id.name == "Codex")
  #expect(groups.first?.memory == 500)
  #expect(groups.first?.cpu == 0.05)
  #expect(ApplicationGroup.collect(rows).count == 1)
  // No parent lookup is needed after the host dies.
  #expect(Array(rows.dropFirst()).groups.first?.memory == 400)
}

@Test func ambiguousHelpersAndConflictingBundles() {
  var helper = row(1, "Codex (Aperitif)")
  #expect(helper.signature == nil)
  helper.owner = ProcessOwner(path: "/Applications/ChatGPT.app", identifier: "com.openai.chat")
  #expect(helper.signature?.name == "ChatGPT")
  var misleading = row(2, "codex")
  misleading.owner = ProcessOwner(path: "/Applications/Other.app", identifier: "org.example.other")
  #expect(misleading.signature == nil)
  #expect(row(3, "Claude Helper (Renderer)").signature == nil)
  #expect(row(1, "codex", start: 0).signature == nil)
  #expect(ProcessOwner.root("/usr/local/bin/codex") == nil)
  #expect([helper, misleading].groups.flatMap(\.rows).count == 1)
  #expect(ApplicationGroup.collect([helper, misleading]).count == 2)
}

@Test func staleProcessIdentity() {
  let id = ProcessIdentity(pid: 123, started: 5)
  #expect(!id.matches(readBack: nil))
  #expect(!id.matches(readBack: 6))
  #expect(id.matches(readBack: 5))
  #expect(!ProcessIdentity(pid: 123, started: 0).matches(readBack: 0))
}

@Test func bundleCachePruned() {
  let original = ProcessOwner(
    path: "/Applications/Claude.app", identifier: "com.anthropic.claudefordesktop")
  var task = row(1, "Claude")
  task.owner = original
  #expect(ProcessReader(previous: [task]).owners[original.path] == original)
  #expect(ProcessReader(previous: []).owners.isEmpty)
}

@Test @MainActor func repeatedRestarts() async throws {
  let preferences = try TestPreferences()
  defer { preferences.clear() }
  let m = Monitor(
    defaults: preferences.defaults, client: OllamaClient { _ in throw OllamaFailure.offline }
  ) { _ in
    SystemSnapshot(
      ticks: nil, cpu: nil, total: 1, used: 1, instant: 0, rows: [], groups: [], missing: 0)
  }
  defer { m.sleep(true) }
  for _ in 0..<20 {
    m.restart()
    m.toggle()
    m.toggle()
  }
  try await waitUntil { m.sample != nil }
  #expect(m.history.count == 1)
  m.toggle()
  let frozen = m.sample?.date
  m.sleep(true)
  m.sleep(false)
  #expect(m.sample?.date == frozen)
}

@Test @MainActor func historyIsBoundedAndDiscontinuous() throws {
  let preferences = try TestPreferences()
  defer { preferences.clear() }
  let m = Monitor(defaults: preferences.defaults)
  var snapshot = SystemSnapshot(
    ticks: nil, cpu: nil, total: 100, used: 30, instant: 0, rows: [], groups: [], missing: 0)
  let origin = snapshot.date
  for i in 0..<120 {
    snapshot.date = origin.addingTimeInterval(Double(i))
    m.record(snapshot)
  }
  #expect(m.history.count == 90)
  #expect(m.history.first?.id == origin.addingTimeInterval(30))
  #expect(m.history.last?.memory == 0.3)
  #expect(m.history.last?.cpu == nil)
  snapshot.date = origin
  m.record(snapshot)
  #expect(m.history.count == 1)
  snapshot.date = origin.addingTimeInterval(600)
  m.record(snapshot)
  #expect(m.history.count == 1)
}

@Test func signingCloneResolvesToRegisteredApplication() {
  let clone = "/tmp/example.code_sign_clone/session/Browser.app.bundle/Contents/MacOS/Browser"
  #expect(ProcessOwner.root(clone) == nil)
  #expect(
    ProcessOwner.root(clone, registered: "/Applications/Browser.app") == "/Applications/Browser.app"
  )
  #expect(
    ProcessOwner.root("/Other.app/Contents/MacOS/Browser", registered: "/Applications/Browser.app")
      == "/Other.app")
}
@Test func matchingProductNamesAcrossViews() {
  var task = row(10, "ChatGPT")
  task.owner = ProcessOwner(path: "/Applications/ChatGPT.app", identifier: "com.openai.codex")
  #expect(ApplicationGroup.collect([task]).first?.name == "Codex")
  #expect([task].groups.first?.id.name == "Codex")
}

@Test func systemPressureFlags() {
  #expect(pressureLabel(1) == "normal")
  #expect(pressureLabel(2) == "warning")
  #expect(pressureLabel(4) == "critical")
  #expect(pressureLabel(0) == "unavailable")
  #expect(pressureLabel(8) == "unavailable")
}

@Test func coverageAndZero() {
  var measured = row(1, "codex")
  measured.cpu = 0
  let unknown = row(2, "codex")
  #expect([measured].sum(\.cpu).value == 0)
  #expect(![measured].sum(\.cpu).partial)
  #expect([unknown].sum(\.cpu).value == nil)
  #expect([measured, unknown].sum(\.cpu).partial)
  let memory = [measured, unknown].sum(\.memory)
  #expect(memory.partial && memory.value == 50)
  #expect(bytes(memory).contains("≥"))
}

@Test func invalidCPUAndAmbiguousNames() {
  let old = row(1, "codex")
  #expect(row(1, "codex", time: 9).utilization(previous: old, elapsed: 1, cores: 1) == nil)
  #expect(row(1, "codex", time: 20).utilization(previous: old, elapsed: 1, cores: 1) == nil)
  #expect(old.utilization(previous: old, elapsed: 1, cores: 0) == nil)
  #expect(
    ProcessOwner(path: "/Applications/Ollama.app", identifier: "org.example.other").signature == nil
  )
  for name in ["node", "python", "zsh", "swiftc"] { #expect(row(1, name).signature == nil) }
}

@Test func chartGapsAndOvercommit() {
  let rows = [row(1, "codex")]
  func point(_ rows: [ProcessSample], _ time: Double, after previous: ResourceHistoryPoint? = nil)
    -> ResourceHistoryPoint
  {
    ResourceHistoryPoint(
      SystemSnapshot(
        date: Date(timeIntervalSince1970: time), ticks: nil, cpu: 0.1, total: 40, used: 20,
        instant: 0, rows: rows, groups: rows.groups, missing: 0), previous: previous)
  }
  let first = point(rows, 1)
  let gap = point(rows + [row(2, "codex")], 2, after: first)
  let last = point(rows, 3, after: gap)
  #expect(first.ai == 1.25 && gap.ai == nil)
  #expect(first.aiSeries != last.aiSeries && first.cpuSeries == last.cpuSeries)
}

@Test @MainActor func inFlightRestart() async throws {
  let gate = DispatchSemaphore(value: 0)
  // The synchronous collector runs off the main actor. Hold its first pass
  // open while the main actor cancels it and schedules a replacement.
  let counts = OSAllocatedUnfairLock(initialState: (started: 0, active: 0, peak: 0))
  let preferences = try TestPreferences()
  defer { preferences.clear() }
  let monitor = Monitor(
    defaults: preferences.defaults, client: OllamaClient { _ in throw OllamaFailure.offline }
  ) { previous in
    let pass = counts.withLock { state in
      state.started += 1
      state.active += 1
      state.peak = max(state.peak, state.active)
      return state.started
    }
    defer { counts.withLock { $0.active -= 1 } }
    if pass == 1 && gate.wait(timeout: .now() + 3) == .timedOut {
      Issue.record("Collector timed out")
    }
    return SystemSnapshot(
      ticks: nil, cpu: previous == nil ? nil : 1, total: 1, used: 1,
      instant: Task.isCancelled ? 1 : 2, rows: [], groups: [], missing: 0)
  }
  defer { monitor.sleep(true) }
  monitor.restart()
  try await waitUntil { counts.withLock { $0.active == 1 } }
  monitor.interval = 5
  #expect(preferences.defaults.integer(forKey: "interval") == 5)
  monitor.sleep(true)
  monitor.sleep(false)
  await Task.yield()
  gate.signal()
  try await waitUntil { monitor.sample != nil }
  monitor.toggle()
  let result = counts.withLock { $0 }
  #expect(result.peak == 1 && result.started == 2 && result.active == 0)
  #expect(monitor.history.count == 1 && monitor.sample?.instant == 2)
  #expect(monitor.sample?.cpu == nil)
}

@Test @MainActor func monitorPreferencesAreIsolated() throws {
  let first = try TestPreferences()
  defer { first.clear() }
  let second = try TestPreferences()
  defer { second.clear() }
  first.defaults.set(5, forKey: "interval")
  first.defaults.set("cpu", forKey: "indicator")
  let monitor = Monitor(defaults: first.defaults)
  monitor.sleep(true)
  #expect(monitor.interval == 5 && monitor.indicator == .cpu)
  monitor.interval = 2
  monitor.indicator = .count
  #expect(first.defaults.integer(forKey: "interval") == 2)
  #expect(first.defaults.string(forKey: "indicator") == "count")
  #expect(second.defaults.object(forKey: "interval") == nil)
  #expect(second.defaults.object(forKey: "indicator") == nil)
}
