import AppKit
import Observation

// XNU exports Dispatch pressure flags on some systems. The key is optional.
// Fall back to the event source when it is absent, restricted or unfamiliar.
func pressureLabel(_ level: UInt32) -> String {
  switch DispatchSource.MemoryPressureEvent(rawValue: UInt(level)) {
  case .normal: "normal"
  case .warning: "warning"
  case .critical: "critical"
  default: "unavailable"
  }
}

private func initialPressure() -> String {
  var level: UInt32 = 0
  var size = MemoryLayout.size(ofValue: level)
  guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0,
    size == MemoryLayout.size(ofValue: level)
  else { return "unavailable" }
  return pressureLabel(level)
}

// A cancelled synchronous system call can finish after a restart. Serialize
// collection across loop generations and skip cancelled work waiting its turn.
private actor Collector {
  let read: @Sendable (SystemSnapshot?) -> SystemSnapshot

  init(_ read: @escaping @Sendable (SystemSnapshot?) -> SystemSnapshot) { self.read = read }

  func snapshot(after previous: SystemSnapshot?) -> SystemSnapshot? {
    guard !Task.isCancelled else { return nil }
    return read(previous)
  }
}

enum MenuBarIndicator: String, CaseIterable {
  case memory, cpu, count, icon
}

@MainActor @Observable
final class Monitor {
  let runtime: LocalRuntime
  private(set) var history: [ResourceHistoryPoint] = []
  private(set) var sample: SystemSnapshot?
  private(set) var pressure = "unavailable"
  @ObservationIgnored private var pressureSource: DispatchSourceMemoryPressure?
  private(set) var paused = false
  private(set) var sleeping = false
  private let defaults: UserDefaults
  var indicator: MenuBarIndicator {
    didSet { defaults.set(indicator.rawValue, forKey: "indicator") }
  }
  var interval: Int {
    didSet {
      defaults.set(interval, forKey: "interval")
      restart()
    }
  }
  @ObservationIgnored private var loop: Task<Void, Never>?
  private let collector: Collector

  init(
    defaults: UserDefaults = .standard,
    client: OllamaClient = OllamaClient(),
    collect: @escaping @Sendable (SystemSnapshot?) -> SystemSnapshot = Sampler.read
  ) {
    self.defaults = defaults
    indicator = MenuBarIndicator(rawValue: defaults.string(forKey: "indicator") ?? "") ?? .memory
    interval = defaults.integer(forKey: "interval") == 5 ? 5 : 2
    runtime = LocalRuntime(client)
    collector = Collector(collect)
  }

  func record(_ snapshot: SystemSnapshot) {
    // Drop discontinuities rather than drawing a line across a clock change or long stall.
    if let last = history.last {
      let delta = snapshot.date.timeIntervalSince(last.id)
      if delta <= 0 || delta > Double(interval * 3) { history.removeAll(keepingCapacity: true) }
    }
    sample = snapshot
    history.append(ResourceHistoryPoint(snapshot, previous: history.last))
    if history.count > 90 { history.removeFirst() }
  }

  func toggle() {
    paused.toggle()
    restart()
  }

  func sleep(_ value: Bool) {
    sleeping = value
    restart()
  }

  // Owned by the application. Each replacement discards in-flight results
  // and takes a fresh baseline so CPU never spans a pause or sleep.
  func restart() {
    loop?.cancel()
    runtime.stop()
    pressureSource?.cancel()
    pressureSource = nil
    guard !paused && !sleeping else { return }
    runtime.start()
    pressure = initialPressure()
    let source = DispatchSource.makeMemoryPressureSource(
      eventMask: [.normal, .warning, .critical], queue: .main)
    pressureSource = source
    source.setEventHandler { [weak self] in
      guard let self, let current = self.pressureSource else { return }
      let flags = current.data
      if flags.contains(.critical) {
        self.pressure = "critical"
      } else if flags.contains(.warning) {
        self.pressure = "warning"
      } else if flags.contains(.normal) {
        self.pressure = "normal"
      }
    }
    source.activate()
    history.removeAll(keepingCapacity: true)
    sample = nil
    loop = Task(priority: .utility) { [weak self, interval, collector] in
      var previous: SystemSnapshot?
      while !Task.isCancelled, self != nil {
        guard let snapshot = await collector.snapshot(after: previous),
          !Task.isCancelled, self != nil
        else { return }
        self?.record(snapshot)
        previous = snapshot
        try? await Task.sleep(for: .seconds(interval))
      }
    }
  }
}

struct ResourceHistoryPoint: Identifiable {
  let id: Date
  let ai: Double?
  let cpu: Double?
  let memory: Double?
  let aiSeries: Date
  let cpuSeries: Date
  let memorySeries: Date

  init(_ sample: SystemSnapshot, previous: Self? = nil) {
    id = sample.date
    let footprint = sample.ai.sum(\.memory)
    ai =
      sample.total == 0 || footprint.partial
      ? nil : footprint.value.map { Double($0) / Double(sample.total) }
    cpu = sample.cpu
    memory = sample.total == 0 ? nil : sample.used.map { Double($0) / Double(sample.total) }
    // A missing value ends only its own line, leaving other series continuous.
    aiSeries = previous?.ai == nil ? id : previous?.aiSeries ?? id
    cpuSeries = previous?.cpu == nil ? id : previous?.cpuSeries ?? id
    memorySeries = previous?.memory == nil ? id : previous?.memorySeries ?? id
  }
}
