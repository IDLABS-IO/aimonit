import Foundation
import Testing

@testable import AiMonit

private let loaded =
  #"{"models":[{"model":"tiny:latest","size":800,"size_vram":700,"context_length":4096,"details":{"family":"llama","parameter_size":"1B","quantization_level":"Q4"}}]}"#
private let inventory =
  #"{"models":[{"name":"tiny:latest","size":900},{"name":"idle"},{"name":"idle"},{"name":"remote:cloud"}]}"#
private let metrics =
  #"{"done":true,"prompt_eval_count":7,"eval_count":12,"eval_duration":500000000,"prompt_eval_duration":1234567,"total_duration":700000000}"#
private let show =
  #"{"model_info":{"general.architecture":"llama","llama.context_length":8192,"ignored":[1,2]}}"#

private func fixture(_ body: String) -> OllamaClient {
  OllamaClient { _ in (Data(body.utf8), 200) }
}

@Test func modelFields() async throws {
  let models = try await fixture(loaded).models(loaded: true)
  let m = try #require(models.first)
  #expect(m.name == "tiny:latest")
  #expect(m.size == 800 && m.vram == 700 && m.context == 4096)
  #expect(m.details?.parameterSize == "1B" && m.details?.quantizationLevel == "Q4")
  let metadata = try await fixture(show).show(m.name)
  #expect(metadata.architecture == "llama" && metadata.context == 8192)
  let sparse = try await fixture(inventory).models(loaded: false)
  #expect(sparse.count == 3)
  #expect(sparse[1].size == nil && sparse[1].details == nil && sparse[1].context == nil)
  #expect(sparse[2].remote)
}

@Test func malformedAndUnavailable() async {
  for body in ["", "{}", "no", "{\"models\":[{}]}"] {
    await #expect(throws: OllamaFailure.invalid) { try await fixture(body).models(loaded: true) }
  }
  for code in [URLError.timedOut, URLError.cannotConnectToHost] {
    let c = OllamaClient { _ in throw URLError(code) }
    await #expect(throws: code == .timedOut ? OllamaFailure.timeout : .offline) {
      try await c.version()
    }
  }
  let redirect = OllamaClient { _ in (Data(), 302) }
  await #expect(throws: OllamaFailure.rejected) { try await redirect.version() }
}

@Test func generationNanoseconds() throws {
  let g = try JSONDecoder().decode(OllamaGenerationResponse.self, from: Data(metrics.utf8))
  #expect(g.tokensPerSecond == 24)
  #expect(g.inputTokens == 7 && g.outputTokens == 12)
  #expect(g.promptDuration == 1_234_567 && g.totalDuration == 700_000_000)
  for body in [
    #"{"done":true}"#, #"{"done":true,"eval_count":1,"eval_duration":0}"#,
    #"{"done":false,"eval_count":4,"eval_duration":1}"#,
  ] {
    let missing = try JSONDecoder().decode(OllamaGenerationResponse.self, from: Data(body.utf8))
    #expect(missing.tokensPerSecond == nil)
  }
}

private actor Requests {
  var cancelled = false

  func waitForCancellation() async throws {
    do {
      try await Task.sleep(for: .seconds(5))
      Issue.record("Expected request cancellation")
    } catch is CancellationError {
      cancelled = true
      throw CancellationError()
    }
  }

  var paths: [String] = []
  var generates: [Data] = []
  func respond(_ request: URLRequest) throws -> (Data, Int) {
    #expect(request.url?.host == "localhost" && request.url?.port == 11434)
    let path = request.url?.path ?? ""
    paths.append(path)
    switch path {
    case "/api/ps": return (Data(loaded.utf8), 200)
    case "/api/tags": return (Data(inventory.utf8), 200)
    case "/api/version": return (Data(#"{"version":"1.0"}"#.utf8), 200)
    case "/api/show": return (Data(show.utf8), 200)
    case "/api/generate":
      #expect(request.httpMethod == "POST")
      generates.append(try #require(request.httpBody))
      return (Data(metrics.utf8), 200)
    default: throw OllamaFailure.invalid
    }
  }
}

@MainActor private func settle(_ runtime: LocalRuntime) async throws {
  try await waitUntil { runtime.installed != nil && runtime.busy == nil && !runtime.refreshing }
}

@Test @MainActor func runtimeLifecycle() async throws {
  let requests = Requests()
  let r = LocalRuntime(OllamaClient { try await requests.respond($0) })
  r.start()
  defer { r.stop() }
  try await settle(r)
  #expect(r.loaded?.count == 1 && r.installed?.count == 2 && r.version == "1.0")
  #expect(r.events.isEmpty && r.excludedRemote)
  #expect(await requests.generates.isEmpty)
  let model = try #require(r.loaded?.first)
  r.perform(.test, model: model)
  try await settle(r)
  #expect(r.sessions.last?.result?.tokensPerSecond == 24)
  r.perform(.unload, model: model)
  try await settle(r)
  let calls = await requests.generates
  try #require(calls.count == 2)
  let test = try JSONSerialization.jsonObject(with: calls[0]) as? [String: Any]
  #expect(test?["stream"] as? Bool == false)
  #expect((test?["options"] as? [String: Int])?["num_predict"] == 16)
  let unload = try JSONSerialization.jsonObject(with: calls[1]) as? [String: Any]
  #expect(unload?["keep_alive"] as? Int == 0 && unload?["prompt"] as? String == "")
  #expect(r.sessions.count == 1)
  r.accept([], at: Date())
  #expect(r.events.last?.loaded == false)
  r.accept([model], at: Date())
  #expect(r.events.last?.loaded == true)
  let events = r.events.map(\.id)
  r.start()
  try await settle(r)
  #expect(r.sessions.count == 1 && r.events.map(\.id) == events)
  r.stop()
  r.perform(.test, model: model)
  #expect(r.busy == nil)
}

@Test @MainActor func pauseCancelsPolling() async throws {
  let requests = Requests()
  let preferences = try TestPreferences()
  defer { preferences.clear() }
  let monitor = Monitor(
    defaults: preferences.defaults,
    client: OllamaClient { req in
      let response = try await requests.respond(req)
      try await requests.waitForCancellation()
      return response
    }
  ) { _ in
    SystemSnapshot(
      ticks: nil, cpu: nil, total: 100, used: 60, instant: 0, rows: [], groups: [], missing: 0)
  }
  defer { monitor.sleep(true) }
  monitor.restart()
  try await waitUntil { await !requests.paths.isEmpty }
  monitor.toggle()
  try await waitUntil { await requests.cancelled }
  #expect(await requests.paths == ["/api/ps"])
  #expect(monitor.runtime.loaded == nil && monitor.runtime.stopped)
}

@Test @MainActor func reportedMemoryNeverEntersFootprint() async throws {
  let r = LocalRuntime(fixture(loaded))
  r.accept(try await fixture(loaded).models(loaded: true), at: Date())
  let process = ProcessSample(
    id: ProcessIdentity(pid: 1, started: 1), name: "ollama", memory: 100, time: 0, standalone: true)
  let s = SystemSnapshot(
    ticks: nil, cpu: nil, total: 1000, used: 500, instant: 0, rows: [process],
    groups: [process].groups, missing: 0)
  #expect(r.loaded?.first?.size == 800)
  #expect(ResourceHistoryPoint(s).ai == 0.1)
  #expect(ResourceHistoryPoint(s).memory == 0.5)
}

@Test @MainActor func cancellationDuringInference() async throws {
  let requests = Requests()
  let r = LocalRuntime(
    OllamaClient { req in
      let response = try await requests.respond(req)
      if req.url?.path == "/api/generate" { try await requests.waitForCancellation() }
      return response
    })
  r.start()
  defer { r.stop() }
  try await settle(r)
  let model = try #require(r.loaded?.first)
  r.perform(.test, model: model)
  try await waitUntil { await !requests.generates.isEmpty }
  #expect(r.active != nil)
  r.stop()
  try await waitUntil { await requests.cancelled }
  #expect(r.sessions.isEmpty && r.active == nil && r.busy == nil)
  #expect(await requests.generates.count == 1)
}

@Test @MainActor func olderServerKeepsInventory() async throws {
  let r = LocalRuntime(
    OllamaClient { request in
      switch request.url?.path {
      case "/api/tags": return (Data(inventory.utf8), 200)
      default: return (Data(), 404)
      }
    })
  r.start()
  defer { r.stop() }
  try await settle(r)
  #expect(r.status == .partial && r.loaded == nil && r.installed?.count == 2)
}

@Test(arguments: [ModelAction.test, .unload]) @MainActor func remoteMetadataBlocksGeneration(
  _ action: ModelAction
) async throws {
  let requests = Requests()
  let r = LocalRuntime(
    OllamaClient { request in
      if request.url?.path == "/api/show" {
        return (
          Data(
            #"{"remote_host":"example.invalid","model_info":{"general.architecture":"llama"}}"#.utf8
          ), 200
        )
      }
      return try await requests.respond(request)
    })
  r.start()
  defer { r.stop() }
  try await settle(r)
  let model = try #require(r.loaded?.first)
  r.perform(action, model: model)
  try await settle(r)
  #expect(r.loaded?.isEmpty == true && r.excludedRemote)
  #expect(r.actionError == .localOnly)
  #expect(await requests.generates.isEmpty)
}

@Test func conflictingRemoteIdentity() async throws {
  let response = #"{"models":[{"name":"tiny"},{"name":"tiny","remote_host":"example.invalid"}]}"#
  let models = try await fixture(response).models(loaded: true)
  #expect(models.count == 1 && models.first?.remote == true)
}

@Test @MainActor func disconnectAndRefresh() async throws {
  actor Server {
    var online = true
    func toggle() { online.toggle() }
  }
  let server = Server()
  let requests = Requests()
  let runtime = LocalRuntime(
    OllamaClient { request in
      guard await server.online else { throw URLError(.cannotConnectToHost) }
      return try await requests.respond(request)
    })
  runtime.start()
  defer { runtime.stop() }
  try await settle(runtime)
  runtime.accept([], at: Date())
  await server.toggle()
  runtime.refresh()
  try await waitUntil { !runtime.refreshing }
  #expect(runtime.failure == .offline && runtime.loaded == nil && runtime.installed == nil)
  #expect(runtime.version == nil && runtime.updated == nil)
  await server.toggle()
  runtime.refresh()
  try await settle(runtime)
  #expect(runtime.loaded?.count == 1 && runtime.failure == nil)
  #expect(runtime.events.map(\.loaded) == [false])
}

@Test @MainActor func malformedInventoryPreservesLoadedModels() async throws {
  let requests = Requests()
  let runtime = LocalRuntime(
    OllamaClient { request in
      if request.url?.path == "/api/tags" { return (Data("{}".utf8), 200) }
      return try await requests.respond(request)
    })
  runtime.start()
  defer { runtime.stop() }
  try await waitUntil { !runtime.refreshing }
  #expect(runtime.status == .partial && runtime.loaded?.count == 1)
  #expect(runtime.installed == nil && runtime.inventoryDate == nil)
  #expect(await requests.generates.isEmpty)
}

@Test @MainActor func remoteTagsOverrideLoadedSelection() async throws {
  let requests = Requests()
  let client = OllamaClient { request in
    if request.url?.path == "/api/tags" {
      let tags = #"{"models":[{"name":"tiny:latest","remote_host":"example.invalid"}]}"#
      return (Data(tags.utf8), 200)
    }
    return try await requests.respond(request)
  }
  let selection = try #require(try await client.models(loaded: true).first)
  let runtime = LocalRuntime(client)
  runtime.start()
  defer { runtime.stop() }
  try await settle(runtime)
  #expect(runtime.loaded?.isEmpty == true)
  #expect(runtime.installed?.isEmpty == true && runtime.excludedRemote)
  for operation in [ModelAction.test, .unload] {
    runtime.perform(operation, model: selection)
    try await settle(runtime)
  }
  #expect(await requests.generates.isEmpty)
}

@Test @MainActor func remoteRunningModelReconcilesBetweenInventoryPolls() async throws {
  let requests = Requests()
  let runtime = LocalRuntime(
    OllamaClient { request in
      if request.url?.path == "/api/tags" { return (Data(loaded.utf8), 200) }
      return try await requests.respond(request)
    })
  runtime.start()
  defer { runtime.stop() }
  try await settle(runtime)
  let current = try #require(runtime.loaded)
  let selection = try #require(current.first)
  let remote = #"{"models":[{"model":"tiny:latest","remote_model":"other"}]}"#
  runtime.accept(try await fixture(remote).models(loaded: true), at: Date())
  #expect(runtime.excludedRemote && runtime.installed?.isEmpty == true)
  #expect(runtime.loaded?.isEmpty == true && runtime.events.isEmpty)
  runtime.perform(.unload, model: selection)
  #expect(runtime.actionError == .localOnly && runtime.busy == nil)
  runtime.accept(current, at: Date())
  #expect(!runtime.excludedRemote && runtime.installed?.count == 1)
  #expect(runtime.loaded?.count == 1 && runtime.events.isEmpty)
  #expect(await requests.generates.isEmpty)
}

@Test(arguments: [ModelAction.test, .unload]) @MainActor
func staleSelectionDuringPreflight(_ action: ModelAction) async throws {
  let requests = Requests()
  let (gate, release) = AsyncStream<Void>.makeStream()
  let runtime = LocalRuntime(
    OllamaClient { request in
      let response = try await requests.respond(request)
      if request.url?.path == "/api/show" {
        for await _ in gate { break }
      }
      return response
    })
  runtime.start()
  defer {
    release.finish()
    runtime.stop()
  }
  try await settle(runtime)
  let model = try #require(runtime.loaded?.first)
  runtime.perform(action, model: model)
  try await waitUntil { await requests.paths.contains("/api/show") }
  runtime.accept([], at: Date())
  release.finish()
  try await settle(runtime)
  #expect(runtime.actionError == .unsupported)
  #expect(await requests.generates.isEmpty)
}

@Test @MainActor func missingTagsCannotClearRemoteEvidence() async throws {
  let requests = Requests()
  let runtime = LocalRuntime(
    OllamaClient { request in
      if request.url?.path == "/api/tags" {
        let remote = #"{"models":[{"name":"tiny:latest","remote_model":"other"}]}"#
        let count = await requests.paths.filter { $0 == "/api/ps" }.count
        return (Data((count == 1 ? remote : "{}").utf8), 200)
      }
      return try await requests.respond(request)
    })
  runtime.start()
  defer { runtime.stop() }
  try await settle(runtime)
  runtime.refresh()
  try await waitUntil { !runtime.refreshing }
  #expect(runtime.installed == nil && runtime.excludedRemote)
  #expect(runtime.loaded?.isEmpty == true)
}
