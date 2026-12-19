import AppKit

struct ProcessOwner: Hashable {
  let path: String
  let name: String
  let identifier: String?

  // Nested Electron helpers, including orphaned renderers, belong to the outer app.
  static func root(_ executable: String, registered: @autoclosure () -> String? = nil) -> String? {
    if executable.contains(".code_sign_clone/"), executable.contains(".app.bundle/Contents/") {
      guard let path = registered(), path.hasSuffix(".app") else { return nil }
      return path
    }
    guard let marker = executable.range(of: ".app/Contents/") else { return nil }
    return String(executable[..<marker.lowerBound]) + ".app"
  }

  var signature: WorkloadSignature? {
    switch identifier {
    case "com.openai.codex": return WorkloadSignature.match("Codex")
    case "com.openai.chat": return WorkloadSignature.match("ChatGPT")
    case "com.anthropic.claudefordesktop": return WorkloadSignature.match("Claude")
    case "com.todesktop.230313mzl4w4u92": return WorkloadSignature.match("Cursor")
    case "com.electron.ollama": return WorkloadSignature.match("Ollama")
    case "com.openai.codex.helper": return nil
    default:
      // Avoid treating unrelated apps containing a similarly named tool as AI.
      guard !["codex", "chatgpt", "claude", "cursor", "ollama"].contains(name.lowercased()) else {
        return nil
      }
      return WorkloadSignature.match(name)
    }
  }

  init(path: String, identifier: String?) {
    self.path = path
    self.name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    self.identifier = identifier
  }
}

extension ProcessSample {
  var signature: WorkloadSignature? {
    if let owner { return owner.signature }
    guard id.started != 0, standalone else { return nil }
    return WorkloadSignature.match(name)
  }
}

struct ApplicationGroup: Identifiable {
  let id: String
  let name: String
  let rows: [ProcessSample]
  let memory: UInt64?

  static func collect(_ rows: [ProcessSample]) -> [Self] {
    Dictionary(grouping: rows) { row in
      row.owner?.path ?? row.signature?.name ?? "pid-\(row.id.pid)-\(row.id.started)"
    }.compactMap { key, members in
      guard let first = members.first else { return nil }
      return Self(
        id: key, name: first.signature?.name ?? first.owner?.name ?? first.name, rows: members,
        memory: members.sum(\.memory).value)
    }.sorted { ($0.memory ?? 0) > ($1.memory ?? 0) }
  }
}

private func usage(_ pid: Int32) -> rusage_info_v2? {
  var info = rusage_info_v2()
  let status = withUnsafeMutablePointer(to: &info) {
    proc_pid_rusage(
      pid, RUSAGE_INFO_V2, UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
  }
  return status == 0 ? info : nil
}

struct ProcessReader {
  // Retain metadata only for bundles represented in the previous or current sample.
  private(set) var owners: [String: ProcessOwner] = [:]
  private var buffer = [CChar](repeating: 0, count: 4096)

  init(previous: [ProcessSample]) {
    for row in previous {
      if let owner = row.owner { owners[owner.path] = owner }
    }
  }

  mutating func read(_ pid: Int32, previous: ProcessSample?) -> ProcessSample? {
    let first = usage(pid)
    let length = proc_name(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    let name = String(
      decoding: buffer.prefix(Int(length)).map(UInt8.init(bitPattern:)), as: UTF8.self)
    guard let first else {
      return ProcessSample(
        id: ProcessIdentity(pid: pid, started: 0), name: name, memory: nil, time: nil)
    }
    let id = ProcessIdentity(pid: pid, started: first.ri_proc_start_abstime)
    var owner: ProcessOwner?
    var standalone = false
    if let previous, previous.id == id, previous.name == name,
      previous.owner != nil || previous.standalone
    {
      owner = previous.owner
      standalone = previous.standalone
    } else {
      let size = proc_pidpath(pid, &buffer, UInt32(buffer.count))
      if size > 0 {
        let path = String(
          decoding: buffer.prefix(Int(size)).map(UInt8.init(bitPattern:)), as: UTF8.self)
        if let root = ProcessOwner.root(
          path, registered: NSRunningApplication(processIdentifier: pid)?.bundleURL?.path)
        {
          owner =
            owners[root]
            ?? ProcessOwner(path: root, identifier: Bundle(path: root)?.bundleIdentifier)
          owners[root] = owner
        } else {
          standalone =
            !path.contains(".app.bundle/") && URL(fileURLWithPath: path).lastPathComponent == name
        }
      }
    }
    // A task can disappear or the PID can be recycled during the metadata reads.
    guard let last = usage(pid), id.matches(readBack: last.ri_proc_start_abstime) else {
      return nil
    }
    return ProcessSample(
      id: id, name: name, memory: last.ri_phys_footprint,
      time: last.ri_user_time + last.ri_system_time, owner: owner, standalone: standalone)
  }
}
