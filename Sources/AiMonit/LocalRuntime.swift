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
  private(set) var excludedRemote = false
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
    excludedRemote = false
    loaded = nil
    installed = nil
    inventoryDate = nil
    version = nil
    updated = nil
    failure = nil
    actionError = nil
    info.removeAll()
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
          if let current {
            self?.accept(current.filter { !$0.remote }, at: Date())
          } else {
            self?.loaded = nil
            self?.updated = nil
            self?.failure = .unsupported
          }
          if ContinuousClock.now >= inventoryDue {
            let version = try? await client.version()
            try Task.checkCancellation()
            let models = try? await client.models(loaded: false)
            try Task.checkCancellation()
            self?.version = version
            self?.excludedRemote =
              (models ?? []).contains(where: { $0.remote })
              || (current ?? []).contains(where: { $0.remote })
            self?.installed = models?.filter { !$0.remote }
            self?.inventoryDate = models == nil ? nil : Date()
            let valid = Set(((models ?? []) + (current ?? [])).map(\.name))
            self?.info = self?.info.filter { valid.contains($0.key) } ?? [:]
            inventoryDue = .now.advanced(by: .seconds(60))
          }
          retry = current == nil ? min(120, retry * 2) : 5
        } catch {
          guard !Task.isCancelled else { return }
          self?.excludedRemote = false
          self?.failure = error as? OllamaFailure ?? .offline
          self?.loaded = nil
          self?.updated = nil
          self?.installed = nil
          self?.inventoryDate = nil
          self?.version = nil
          self?.info.removeAll()
          inventoryDue = .now
          retry = min(120, retry * 2)
        }
        self?.refreshing = false
        try? await Task.sleep(for: .seconds(retry))
      }
    }
  }

  func accept(_ models: [OllamaModel], at date: Date) {
    if let loaded {
      let old = Set(loaded.map(\.name))
      let new = Set(models.map(\.name))
      for name in old.symmetricDifference(new).sorted().suffix(48) {
        events.append(ModelEvent(name: name, date: date, loaded: new.contains(name)))
      }
      events = Array(events.suffix(48))
    }
    loaded = models
    updated = date
    failure = nil
  }

  func perform(_ operation: ModelAction, model: OllamaModel) {
    guard !stopped, busy == nil, !model.remote else { return }
    let name = model.name
    guard operation == .inspect || info[name]?.remote != true else {
      actionError = .localOnly
      return
    }
    guard
      operation == .inspect || loaded?.contains(where: { $0.name == name && !$0.remote }) == true
    else { return }
    busy = operation
    actionError = nil
    action = Task { [weak self, client] in
      do {
        if operation != .unload {
          let metadata = try await client.show(name)
          try Task.checkCancellation()
          self?.info[name] = metadata
          if operation == .test {
            guard !metadata.remote, metadata.architecture != nil else {
              throw OllamaFailure.localOnly
            }
            guard self?.loaded?.contains(where: { $0.name == name }) == true else {
              throw OllamaFailure.unsupported
            }
            self?.active = InferenceSession(name: name, start: Date())
          }
        }
        if operation != .inspect {
          let report = try await client.generate(model, unload: operation == .unload)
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
