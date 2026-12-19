import Foundation

func tr(_ key: String) -> String {
  let bundle: Bundle = Bundle.main.bundleURL.pathExtension == "app" ? .main : .module
  return bundle.localizedString(forKey: key, value: nil, table: nil)
}

func bytes(_ value: UInt64?) -> String {
  guard let value else { return "—" }
  return value.formatted(.byteCount(style: .memory, allowedUnits: [.kb, .mb, .gb, .tb]))
}

func percent(_ value: Double?) -> String {
  value?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
}

func bytes(_ total: ProcessTotal<UInt64>, estimated: Bool = false) -> String {
  guard let value = total.value else { return "—" }
  return (estimated ? "≈ " : "") + (total.partial ? "≥ " : "") + bytes(value)
}

func percent(_ total: ProcessTotal<Double>) -> String {
  (total.partial ? "≥ " : "") + percent(total.value)
}
