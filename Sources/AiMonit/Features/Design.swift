import SwiftUI

enum Design {
  private static func pair(_ dark: Int, _ light: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: 1)
      })
  }
  static let window = pair(0x181C1B, 0xF7F6F2)
  static let sidebar = pair(0x1C2220, 0xEDECE6)
  static let surface = pair(0x222927, 0xFFFFFF)
  static let hover = pair(0x293330, 0xEAE9E3)
  static let teal = pair(0x182B29, 0xE1F0EB)
  static let selected = pair(0x25443C, 0xD3E9E1)
  static let mint = pair(0x57DFC0, 0x0B7A64)
  static let cloud = pair(0x2F8475, 0x7FBFB1)
  static let other = pair(0x56625E, 0xB4BAB7)
  static let text = pair(0xE9EFED, 0x1B2120)
  static let secondary = pair(0xA0ACA7, 0x4F5A56)
  static let muted = pair(0x7E8B86, 0x66716D)
  static let warning = pair(0xE5B66B, 0x9A5F0E)
  static let critical = pair(0xE57373, 0xB83A34)
  static let line = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? .white.withAlphaComponent(0.07) : .black.withAlphaComponent(0.08)
    })
  static let page = Font.system(size: 27, weight: .semibold)
  static let primaryMetric = Font.system(size: 30, weight: .semibold).monospacedDigit()
  static let section = Font.system(size: 17, weight: .semibold)
  static let body = Font.system(size: 13)
  static let detail = Font.system(size: 12)
  static let caption = Font.system(size: 11, weight: .medium)
  static let margin: CGFloat = 28
  static let gap: CGFloat = 24
  static let inset: CGFloat = 16
  static let control: CGFloat = 8
  static let radius: CGFloat = 10
  static let controlRadius: CGFloat = 6

  static func pressure(_ level: String) -> Color? {
    switch level {
    case "warning": warning
    case "critical": critical
    default: nil
    }
  }
}

extension View {
  func surface() -> some View {
    background(Design.surface, in: .rect(cornerRadius: Design.radius))
  }
}

struct ActionStyle: ButtonStyle {
  var primary = false
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .medium))
      .foregroundStyle(primary ? Design.window : Design.text)
      .padding(.horizontal, 12).frame(minHeight: 28)
      .background(
        primary ? Design.mint : Design.hover, in: .rect(cornerRadius: Design.controlRadius)
      )
      .overlay(RoundedRectangle(cornerRadius: Design.controlRadius).strokeBorder(Design.line))
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
  }
}

struct StateMessage: View {
  let symbol: String
  let title: String
  var detail: String?
  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Design.muted)
      Text(title).font(.headline)
      if let detail {
        Text(detail).font(Design.detail).foregroundStyle(Design.secondary).frame(maxWidth: 420)
      }
    }.multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity).surface()
  }
}

struct MonitoringLabel: View {
  let monitor: Monitor
  var compact = false
  private var state: (String, Color) {
    if monitor.paused {
      let time = monitor.sample?.date.formatted(date: .omitted, time: .shortened)
      return ([tr("paused"), time].compactMap { $0 }.joined(separator: " · "), Design.secondary)
    }
    guard let sample = monitor.sample else { return (tr("loading"), Design.muted) }
    if let alert = Design.pressure(monitor.pressure) {
      return (tr("pressure") + " · " + tr(monitor.pressure), alert)
    }
    if monitor.runtime.active != nil { return (tr("testing"), Design.mint) }
    if sample.missing > 0 || sample.rows.contains(where: { $0.memory == nil })
      || monitor.runtime.failure != nil || monitor.runtime.status == .partial
    {
      return (tr("partialShort"), Design.warning)
    }
    return (tr("monitoring"), Design.mint)
  }
  var body: some View {
    let (label, color) = state
    HStack(spacing: 6) {
      Circle().fill(color).frame(width: 7, height: 7)
      Text(label).lineLimit(1)
    }.font(compact ? Design.caption : Design.detail).foregroundStyle(color)
  }
}
