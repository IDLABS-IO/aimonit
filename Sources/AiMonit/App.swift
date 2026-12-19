import SwiftUI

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

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
@main struct AiMonit: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @State private var monitor: Monitor
  @AppStorage("appearance") var appearance = "auto"
  private let status: StatusItem
  static func apply(_ value: String) {
    NSApp.appearance =
      value == "auto" ? nil : NSAppearance(named: value == "dark" ? .darkAqua : .aqua)
  }

  init() {
    let state = Monitor()
    _monitor = State(initialValue: state)
    let center = NSWorkspace.shared.notificationCenter
    for (event, sleeping) in [
      (NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false),
    ] {
      _ = center.addObserver(forName: event, object: nil, queue: .main) { [weak state] _ in
        MainActor.assumeIsolated { state?.sleep(sleeping) }
      }
    }
    status = StatusItem(state)
    state.restart()
  }

  var body: some Scene {
    WindowGroup("AiMonit", id: "main") {
      MainContent(monitor: monitor, status: status).onAppear { Self.apply(appearance) }.frame(
        minWidth: 810, minHeight: 550)
    }.defaultSize(width: 1050, height: 710)
      .commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .windowArrangement) {
          Button(tr("show")) { status.toggle() }.keyboardShortcut(
            "m", modifiers: [.command, .shift])
        }
      }
    Settings {
      Form {
        Picker(tr("refresh"), selection: Bindable(monitor).interval) {
          ForEach([2, 5], id: \.self) { Text($0.formatted() + "\u{202F}s").tag($0) }
        }
        Picker(tr("indicator"), selection: Bindable(monitor).indicator) {
          ForEach(["memory", "cpu", "count", "icon"], id: \.self) { Text(tr($0)).tag($0) }
        }
        Picker(tr("appearance"), selection: $appearance) {
          ForEach(["auto", "light", "dark"], id: \.self) { Text(tr($0)).tag($0) }
        }.pickerStyle(.segmented).onChange(of: appearance) { _, value in Self.apply(value) }
      }.tint(Color(red: 0.06, green: 0.55, blue: 0.47)).formStyle(.grouped).frame(
        width: 460, height: 200)
    }
  }

}

// WindowGroup can retain its content after close. Detach the chart and process
// views while the window is closed, leaving the shared sampler running.
private struct MainContent: View {
  let monitor: Monitor
  let status: StatusItem
  @State private var visible = true

  var body: some View {
    SwiftUI.Group {
      if visible { Dashboard(monitor: monitor, status: status) } else { Color.clear }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
      if let window = event.object as? NSWindow, window.title == "AiMonit" { visible = false }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
      event in
      if let window = event.object as? NSWindow, window.title == "AiMonit" { visible = true }
    }
  }
}
