import Foundation

struct OllamaModel: Decodable, Identifiable, Sendable {
  let name: String
  let size: UInt64?
  let vram: UInt64?
  let context: UInt64?
  let details: ModelDetails?
  let remote: Bool
  var id: String { name }

  enum CodingKeys: String, CodingKey {
    case name, model, size, details
    case sizeVRAM = "size_vram"
    case contextLength = "context_length"
    case remoteHost = "remote_host"
    case remoteModel = "remote_model"
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let names = [
      try? c.decode(String.self, forKey: .name), try? c.decode(String.self, forKey: .model),
    ]
    let value = names.compactMap { $0 }.first { !$0.isEmpty }
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw OllamaFailure.invalid
    }
    name = value
    size = try? c.decode(UInt64.self, forKey: .size)
    vram = try? c.decode(UInt64.self, forKey: .sizeVRAM)
    context = try? c.decode(UInt64.self, forKey: .contextLength)
    details = try? c.decode(ModelDetails.self, forKey: .details)
    remote =
      c.contains(.remoteHost) || c.contains(.remoteModel)
      || names.compactMap { $0 }.contains { name in
        let key = name.lowercased()
        return key.hasSuffix(":cloud") || key.hasSuffix("-cloud") || key.hasPrefix("cloud/")
      }
  }
}

struct ModelDetails: Decodable, Sendable {
  enum CodingKeys: String, CodingKey {
    case family
    case parameterSize = "parameter_size"
    case quantizationLevel = "quantization_level"
  }

  let family: String?
  let parameterSize: String?
  let quantizationLevel: String?
}

struct ModelInfo: Decodable, Sendable {
  let architecture: String?
  let context: UInt64?
  let remote: Bool
  let details: ModelDetails?
  enum Keys: String, CodingKey {
    case details
    case modelInfo = "model_info"
    case remoteHost = "remote_host"
    case remoteModel = "remote_model"
  }
  // model_info is heterogeneous. Read only the fields needed by the inspector.
  struct Field: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    remote = c.contains(.remoteHost) || c.contains(.remoteModel)
    details = try? c.decode(ModelDetails.self, forKey: .details)
    let info = try? c.nestedContainer(keyedBy: Field.self, forKey: .modelInfo)
    let arch = try? info?.decode(String.self, forKey: Field(stringValue: "general.architecture"))
    architecture = arch
    context = arch.flatMap {
      try? info?.decode(UInt64.self, forKey: Field(stringValue: $0 + ".context_length"))
    }
  }
}

struct OllamaGenerationResponse: Decodable, Sendable {
  enum CodingKeys: String, CodingKey {
    case done
    case doneReason = "done_reason"
    case inputTokens = "prompt_eval_count"
    case outputTokens = "eval_count"
    case promptDuration = "prompt_eval_duration"
    case generationDuration = "eval_duration"
    case totalDuration = "total_duration"
  }

  let done: Bool
  let doneReason: String?
  let inputTokens: UInt64?
  let outputTokens: UInt64?
  let promptDuration: UInt64?
  let generationDuration: UInt64?
  let totalDuration: UInt64?
  var tokensPerSecond: Double? {
    guard done, let n = outputTokens, let ns = generationDuration, ns > 0 else { return nil }
    return Double(n) * 1e9 / Double(ns)
  }
}

enum OllamaFailure: String, Error {
  case offline, timeout, invalid, rejected, localOnly, unsupported
}

private final class LoopbackDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

struct OllamaClient: Sendable {
  typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
  private let send: Transport

  init(send: @escaping Transport) { self.send = send }

  init() {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.connectionProxyDictionary = [:]
    config.timeoutIntervalForResource = 90
    let session = URLSession(configuration: config)
    let delegate = LoopbackDelegate()
    send = { request in
      let (data, response) = try await session.data(for: request, delegate: delegate)
      return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
  }

  private func request<T: Decodable & Sendable>(
    _ endpoint: String, body: Data? = nil, timeout: Double = 3
  ) async throws -> T {
    guard let base = URL(string: "http://localhost:11434/api/") else { throw OllamaFailure.invalid }
    var request = URLRequest(
      url: base.appendingPathComponent(endpoint),
      timeoutInterval: timeout)
    if let body {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    do {
      try Task.checkCancellation()
      let (data, status) = try await send(request)
      try Task.checkCancellation()
      guard status != 404 else { throw OllamaFailure.unsupported }
      guard (200..<300).contains(status) else { throw OllamaFailure.rejected }
      return try JSONDecoder().decode(T.self, from: data)
    } catch is CancellationError {
      throw CancellationError()
    } catch let error as OllamaFailure {
      throw error
    } catch let error as URLError {
      if error.code == .cancelled { throw CancellationError() }
      throw error.code == .timedOut ? OllamaFailure.timeout : OllamaFailure.offline
    } catch {
      throw OllamaFailure.invalid
    }
  }

  private struct Version: Decodable {
    let version: String
  }

  private struct Inventory: Decodable {
    let models: [OllamaModel]
  }

  func version() async throws -> String {
    let response: Version = try await request("version")
    guard !response.version.isEmpty else { throw OllamaFailure.invalid }
    return response.version
  }
  func models(loaded: Bool) async throws -> [OllamaModel] {
    let inventory: Inventory = try await request(loaded ? "ps" : "tags")
    // Conflicting records must never let a local-looking duplicate win.
    let remoteNames = Set(inventory.models.filter(\.remote).map(\.name))
    var seen = Set<String>()
    return inventory.models.filter {
      ($0.remote || !remoteNames.contains($0.name)) && seen.insert($0.name).inserted
    }
  }

  func show(_ name: String) async throws -> ModelInfo {
    try await request("show", body: JSONEncoder().encode(["model": name]), timeout: 10)
  }

  private struct GenerationRequest: Encodable {
    struct Options: Encodable {
      let predictionLimit = 16
      enum CodingKeys: String, CodingKey { case predictionLimit = "num_predict" }
    }
    let model: String
    let prompt: String
    let stream = false
    let keepAlive: Int?
    let options: Options?

    enum CodingKeys: String, CodingKey {
      case model, prompt, stream, options
      case keepAlive = "keep_alive"
    }
  }

  func generate(_ model: OllamaModel, unload: Bool) async throws -> OllamaGenerationResponse {
    guard !model.remote else { throw OllamaFailure.localOnly }
    let payload = GenerationRequest(
      model: model.name, prompt: unload ? "" : "Count from one to five.",
      keepAlive: unload ? 0 : nil, options: unload ? nil : .init())
    let response: OllamaGenerationResponse = try await request(
      "generate", body: JSONEncoder().encode(payload), timeout: unload ? 10 : 60)
    guard response.done,
      unload || (response.doneReason != "load" && response.doneReason != "unload")
    else { throw OllamaFailure.invalid }
    return response
  }
}
