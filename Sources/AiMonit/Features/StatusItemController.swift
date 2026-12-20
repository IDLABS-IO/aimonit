import SwiftUI

@MainActor final class StatusItemController: NSObject, NSPopoverDelegate {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let panel = NSPopover()
  private let monitor: Monitor
  private let waveform = NSImage(
    systemSymbolName: "waveform.path.ecg", accessibilityDescription: "AiMonit")
  private let pauseImage = NSImage(
    systemSymbolName: "pause.fill", accessibilityDescription: tr("paused"))
  var openMain: (() -> Void)?
  var settings: (() -> Void)?

  init(_ monitor: Monitor) {
    self.monitor = monitor
    super.init()
    panel.behavior = .transient
    panel.delegate = self
    item.button?.target = self
    item.button?.action = #selector(toggle)
    item.button?.imagePosition = .imageLeading
    item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    item.button?.setAccessibilityLabel("AiMonit")
    refresh()
  }

  @objc func toggle() {
    guard let button = item.button else { return }
    if panel.isShown {
      close()
    } else {
      panel.appearance = NSApp.appearance
      let scheme: ColorScheme =
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
      panel.contentViewController = NSHostingController(
        rootView: Popover(monitor: monitor, status: self).environment(\.colorScheme, scheme))
      panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
  }

  func popoverDidClose(_ notification: Notification) {
    panel.contentViewController = nil
  }

  func showMain() {
    close()
    NSApp.activate(ignoringOtherApps: true)
    openMain?()
  }

  func close() { panel.performClose(nil) }

  func refresh() {
    withObservationTracking {
      let paused = monitor.paused
      let sample = monitor.sample
      let mode = monitor.indicator
      let button = item.button
      let image = paused ? pauseImage : waveform
      if button?.image !== image { button?.image = image }
      button?.toolTip = tr(
        paused
          ? "paused"
          : sample == nil ? "loading" : (sample?.missing ?? 0) > 0 ? "partial" : "monitoring")
      guard mode != .icon else {
        button?.title = ""
        return
      }
      guard let snapshot = sample else {
        button?.title = " …"
        return
      }
      let value: String
      switch mode {
      case .cpu: value = percent(snapshot.ai.sum(\.cpu))
      case .count: value = snapshot.rows.isEmpty ? "—" : String(snapshot.groups.count)
      default: value = bytes(snapshot.ai.sum(\.memory), estimated: true)
      }
      var title = " AI " + value
      // Only a rate belonging to an ongoing request can be shown as live.
      if mode == .memory, !paused, let active = monitor.runtime.active {
        if let report = active.result, report.tokensPerSecond != nil {
          title += " · " + speed(report)
        } else {
          title += " · " + tr("testing")
        }
      }
      if button?.title != title { button?.title = title }
    } onChange: { [weak self] in
      Task { @MainActor in self?.refresh() }
    }
  }
}
