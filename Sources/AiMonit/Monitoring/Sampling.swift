import Darwin
import Foundation
import IOKit.ps

struct CPUTicks {
  let busy: UInt64
  let idle: UInt64

  func utilization(since old: Self) -> Double? {
    guard busy >= old.busy, idle >= old.idle else { return nil }
    let work = Double(busy - old.busy)
    let total = work + Double(idle - old.idle)
    return total > 0 ? work / total : nil
  }
}

struct ProcessIdentity: Hashable {
  let pid: Int32
  let started: UInt64
  func matches(readBack: UInt64?) -> Bool { started != 0 && readBack == started }
}

struct ProcessSample: Identifiable {
  let id: ProcessIdentity
  let name: String
  let memory: UInt64?
  let time: UInt64?
  var cpu: Double?
  var owner: ProcessOwner?
  var standalone = false

  func utilization(previous: Self, elapsed: UInt64, cores: Int) -> Double? {
    guard id.started != 0, previous.id == id, elapsed > 0, cores > 0,
      let time, let before = previous.time, time >= before
    else { return nil }
    // Both proc_pid_rusage times and mach_absolute_time use Mach ticks.
    let fraction = Double(time - before) / Double(elapsed) / Double(cores)
    return fraction <= 1 ? fraction : nil
  }
}

enum WorkloadKind: String {
  case local, cloud, hybrid
}

struct WorkloadSignature: Hashable {
  let name: String
  let kind: WorkloadKind

  static let registry: [WorkloadSignature] = [
    .init(name: "Ollama", kind: .local), .init(name: "LM Studio", kind: .local),
    .init(name: "Claude", kind: .cloud), .init(name: "Claude Code", kind: .cloud),
    .init(name: "Codex", kind: .cloud), .init(name: "ChatGPT", kind: .cloud),
    .init(name: "Cursor", kind: .hybrid), .init(name: "Windsurf", kind: .hybrid),
    .init(name: "Jan", kind: .hybrid), .init(name: "GPT4All", kind: .local),
    .init(name: "Open WebUI", kind: .hybrid), .init(name: "MLX", kind: .local),
    .init(name: "llama.cpp", kind: .local),
  ]

  static func match(_ name: String) -> Self? {
    var key = name.lowercased()
    switch key {
    case "claude" where name == "claude": key = "claude code"
    case "llama-server", "llama-cli": key = "llama.cpp"
    case "mlx_lm.server", "mlx_lm.generate": key = "mlx"
    case "open-webui": key = "open webui"
    case "ollama_llama_server": key = "ollama"
    default: break
    }
    return registry.first {
      let base = $0.name.lowercased()
      return key == base
    }
  }
}

struct AIWorkload: Identifiable {
  let id: WorkloadSignature
  let rows: [ProcessSample]
  var memory: UInt64? { rows.sum(\.memory).value }
  var cpu: Double? { rows.sum(\.cpu).value }
}

struct ProcessTotal<Value> {
  let value: Value?
  let partial: Bool
}

extension Array where Element == ProcessSample {
  func sum<T: AdditiveArithmetic>(_ key: KeyPath<ProcessSample, T?>) -> ProcessTotal<T> {
    var total = T.zero
    var measured = 0
    for row in self {
      if let value = row[keyPath: key] {
        total += value
        measured += 1
      }
    }
    return ProcessTotal(
      value: measured == 0 ? nil : total, partial: measured > 0 && measured < count)
  }

  var groups: [AIWorkload] {
    var result: [WorkloadSignature: [ProcessSample]] = [:]
    for row in self {
      if let signature = row.signature {
        result[signature, default: []].append(row)
      }
    }
    return result.map { AIWorkload(id: $0.key, rows: $0.value) }
      .sorted { ($0.memory ?? 0) > ($1.memory ?? 0) }
  }
}

struct SystemSnapshot {
  var date = Date()
  var applications: [ApplicationGroup] = []
  var swap: UInt64?
  var battery: Double? = nil
  let ticks: CPUTicks?
  let cpu: Double?
  let total: UInt64
  let used: UInt64?
  let instant: UInt64
  let rows: [ProcessSample]
  let groups: [AIWorkload]
  let missing: Int
  var ai: [ProcessSample] { groups.flatMap(\.rows) }

  static func usage(total: UInt64, free: UInt64, inactive: UInt64) -> UInt64? {
    guard free <= total, inactive <= total - free else { return nil }
    return total - free - inactive
  }
}

enum Sampler {
  static func read(previous: SystemSnapshot?) -> SystemSnapshot {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var stats = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / 4)
    let status = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    let (user, system, idle, nice) = stats.cpu_ticks
    let ticks =
      status == KERN_SUCCESS
      ? CPUTicks(busy: UInt64(user) + UInt64(system) + UInt64(nice), idle: UInt64(idle)) : nil
    var vm = vm_statistics64()
    count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / 4)
    let ok = withUnsafeMutablePointer(to: &vm) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &count)
      }
    }
    let total = ProcessInfo.processInfo.physicalMemory
    let page = UInt64(getpagesize())
    let used =
      ok == KERN_SUCCESS
      ? SystemSnapshot.usage(
        total: total,
        free: UInt64(vm.free_count) * page, inactive: UInt64(vm.inactive_count) * page) : nil
    let now = mach_absolute_time()
    let cores = ProcessInfo.processInfo.activeProcessorCount
    let old = Dictionary(uniqueKeysWithValues: (previous?.rows ?? []).map { ($0.id.pid, $0) })
    var pids = [Int32](repeating: 0, count: max(1024, Int(proc_listallpids(nil, 0)) + 256))
    let n = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    var missing = n <= 0 || n >= pids.count ? 1 : 0
    var rows: [ProcessSample] = []
    var reader = ProcessReader(previous: previous?.rows ?? [])
    var seen = Set<Int32>()
    for pid in pids.prefix(max(0, Int(n))) where pid > 0 {
      if Task.isCancelled { break }
      guard seen.insert(pid).inserted, var row = reader.read(pid, previous: old[pid]) else {
        missing += 1
        continue
      }
      if let before = old[pid], let previous, now > previous.instant {
        row.cpu = row.utilization(previous: before, elapsed: now - previous.instant, cores: cores)
      }
      rows.append(row)
    }
    rows.sort { ($0.memory ?? 0) > ($1.memory ?? 0) }
    var swap = xsw_usage()
    var size = MemoryLayout.size(ofValue: swap)
    let swapOK = sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0
    return SystemSnapshot(
      applications: ApplicationGroup.collect(rows), swap: swapOK ? swap.xsu_used : nil,
      battery: batteryLevel(), ticks: ticks,
      cpu: previous?.ticks.flatMap { ticks?.utilization(since: $0) },
      total: total, used: used, instant: now, rows: rows, groups: rows.groups, missing: missing)
  }
}

private func batteryLevel() -> Double? {
  guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
  else { return nil }
  for source in sources {
    guard
      let data = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue()
        as? [String: Any],
      data[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
      let current = data[kIOPSCurrentCapacityKey] as? Double,
      let maximum = data[kIOPSMaxCapacityKey] as? Double, maximum > 0
    else { continue }
    return current / maximum
  }
  return nil
}
