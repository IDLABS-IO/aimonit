import Foundation
import Testing

// Wait for an observable condition, with a deadline for broken transitions.
@MainActor func waitUntil(
  _ condition: @MainActor () async -> Bool,
  sourceLocation: SourceLocation = #_sourceLocation
) async throws {
  let deadline = ContinuousClock.now.advanced(by: .seconds(3))
  while await !condition() {
    try #require(
      ContinuousClock.now < deadline, "Condition timed out", sourceLocation: sourceLocation)
    try await Task.sleep(for: .milliseconds(5))
  }
}

struct TestPreferences {
  private let suite = "AiMonitTests." + UUID().uuidString
  let defaults: UserDefaults

  init() throws {
    defaults = try #require(UserDefaults(suiteName: suite))
  }

  func clear() {
    defaults.removePersistentDomain(forName: suite)
  }
}
