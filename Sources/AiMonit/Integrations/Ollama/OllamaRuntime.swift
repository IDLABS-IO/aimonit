import Foundation
import Observation

struct ModelEvent: Identifiable {
  let id = UUID()
  let name: String
  let date: Date
  let loaded: Bool
}

struct InferenceSession: Identifiable {
  let id = UUID()
  let name: String
  let start: Date
  var end: Date?
  var result: OllamaGenerationResponse?
}

enum ModelAction: String { case inspect, test, unload }

enum RuntimeStatus: Equatable {
  case paused, connecting, partial, online
  case failed(OllamaFailure)
}

@MainActor @Observable final class LocalRuntime {
  private var inventory: [OllamaModel]?
  private var running: [OllamaModel]?
  private var remoteTags = Set<String>()
  private var remoteNames = Set<String>()
  var excludedRemote: Bool { !remoteNames.isEmpty }
  private(set) var inventoryDate: Date?
  private(set) var version: String?
  private(set) var installed: [OllamaModel]?
  private(set) var loaded: [OllamaModel]?
  private(set) var updated: Date?
  private(set) var failure: OllamaFailure?
  private(set) var actionError: OllamaFailure?
  private(set) var info: [String: ModelInfo] = [:]
  private(set) var events: [ModelEvent] = []
  private(set) var sessions: [InferenceSession] = []
  private(set) var active: InferenceSession?
  private(set) var busy: ModelAction?
  private(set) var refreshing = false
  private(set) var stopped = true
  @ObservationIgnored private var polling: Task<Void, Never>?
  @ObservationIgnored private var action: Task<Void, Never>?
  private let client: OllamaClient
  init(_ client: OllamaClient) { self.client = client }

  var status: RuntimeStatus {
    if stopped { return .paused }
    if loaded != nil || installed != nil || version != nil {
      return loaded == nil || installed == nil ? .partial : .online
    }
    return failure.map(RuntimeStatus.failed) ?? .connecting
  }

  // One read loop and at most one explicitly requested operation. No network
  // result may be published after its owning task has been cancelled.
  func stop() {
    stopped = true
    polling?.cancel()
    action?.cancel()
    busy = nil
    active = nil
    refreshing = false
  }

  func start() {
    stop()
    stopped = false
    inventory = nil
    running = nil
    remoteNames.removeAll()
    loaded = nil
    installed = nil
    inventoryDate = nil
    version = nil
    updated = nil
    failure = nil
    actionError = nil
    info = info.filter { $0.value.remote }
    // Completed observations survive baseline resets. Never infer transitions across gaps.
    refresh()
  }

  func refresh() {
    guard !stopped else { return }
    polling?.cancel()
    refreshing = true
    polling = Task { [weak self, client] in
      var retry = 5
      var inventoryDue = ContinuousClock.now
      while !Task.isCancelled, self != nil {
        self?.refreshing = true
        do {
          let current: [OllamaModel]?
          do { current = try await client.models(loaded: true) } catch OllamaFailure.unsupported {
            current = nil
          }
          try Task.checkCancellation()
          let observed = Date()
          let refreshInventory = ContinuousClock.now >= inventoryDue
          if refreshInventory {
            let version = try? await client.version()
            try Task.checkCancellation()
            let models = try? await client.models(loaded: false)
            try Task.checkCancellation()
            self?.version = version
            self?.inventory = models
            self?.inventoryDate = models == nil ? nil : Date()
            // A failed inventory request cannot establish that a remote model became local.
            if let models {
              self?.remoteTags = Set(models.filter(\.remote).map(\.name))
              if let current {
                let valid = Set((models + current).map(\.name))
                self?.info = self?.info.filter { valid.contains($0.key) } ?? [:]
              }
            }
            inventoryDue = .now.advanced(by: .seconds(60))
          }
          self?.accept(current, at: observed, inventoryChanged: refreshInventory)
          retry = current == nil ? min(120, retry * 2) : 5
        } catch {
          guard !Task.isCancelled else { return }
          self?.inventory = nil
          self?.running = nil
          self?.remoteNames.removeAll()
          self?.failure = error as? OllamaFailure ?? .offline
          self?.loaded = nil
          self?.updated = nil
          self?.installed = nil
          self?.inventoryDate = nil
          self?.version = nil
          self?.info = self?.info.filter { $0.value.remote } ?? [:]
          inventoryDue = .now
          retry = min(120, retry * 2)
        }
        self?.refreshing = false
        try? await Task.sleep(for: .seconds(retry))
      }
    }
  }

  // Keep the unfiltered inventories so a /ps-only poll can both exclude and
  // restore an installed entry without waiting for another /tags request.
  private func reconcile(inventoryChanged: Bool = false) {
    var remote = remoteTags
    for model in running ?? [] where model.remote { remote.insert(model.name) }
    for (name, details) in info where details.remote { remote.insert(name) }
    if inventoryChanged || remote != remoteNames {
      installed = inventory?.filter { !remote.contains($0.name) }
      remoteNames = remote
    }
    loaded = running?.filter { !remote.contains($0.name) }
  }

  func accept(_ models: [OllamaModel]?, at date: Date, inventoryChanged: Bool = false) {
    let previous = running
    let previouslyRemote = remoteNames
    running = models
    reconcile(inventoryChanged: inventoryChanged)
    if let previous, let models {
      // A change in classification alone is not a load or unload.
      let old = Set(previous.map(\.name))
      let new = Set(models.map(\.name))
      let changed = old.symmetricDifference(new).subtracting(previouslyRemote).subtracting(
        remoteNames)
      for name in changed.sorted().suffix(48) {
        events.append(ModelEvent(name: name, date: date, loaded: new.contains(name)))
      }
      events = Array(events.suffix(48))
    }
    updated = models == nil ? nil : date
    failure = models == nil ? .unsupported : nil
  }

  func perform(_ operation: ModelAction, model: OllamaModel) {
    guard !stopped, busy == nil else { return }
    let name = model.name
    guard !model.remote, !remoteNames.contains(name) else {
      actionError = .localOnly
      return
    }
    let isLoaded = loaded?.contains { $0.name == name } == true
    let isInstalled = installed?.contains { $0.name == name } == true
    guard isLoaded || (operation == .inspect && isInstalled) else {
      actionError = .unsupported
      return
    }
    busy = operation
    actionError = nil
    action = Task { [weak self, client] in
      do {
        let metadata = try await client.show(name)
        try Task.checkCancellation()
        self?.info[name] = metadata
        self?.reconcile()
        if operation != .inspect {
          guard !metadata.remote, self?.remoteNames.contains(name) == false else {
            throw OllamaFailure.localOnly
          }
          guard let current = self?.loaded?.first(where: { $0.name == name }) else {
            throw OllamaFailure.unsupported
          }
          if operation == .test {
            guard metadata.architecture != nil else { throw OllamaFailure.localOnly }
            self?.active = InferenceSession(name: name, start: Date())
          }
          let report = try await client.generate(current, unload: operation == .unload)
          try Task.checkCancellation()
          if var session = self?.active {
            session.end = Date()
            session.result = report
            self?.sessions.append(session)
            if (self?.sessions.count ?? 0) > 24 { self?.sessions.removeFirst() }
          }
          self?.refresh()
        }
      } catch {
        guard !Task.isCancelled else { return }
        self?.actionError = error as? OllamaFailure ?? .offline
        if operation != .inspect { self?.refresh() }
      }
      guard !Task.isCancelled else { return }
      self?.active = nil
      self?.busy = nil
    }
  }
}
