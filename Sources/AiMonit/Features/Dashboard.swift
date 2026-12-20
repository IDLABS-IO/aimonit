import SwiftUI

private enum NavigationPage: String {
  case overview, workloads, models, cloudAI, compare, resources, apps, disk, history
  var symbol: String {
    switch self {
    case .overview: "gauge.with.dots.needle.50percent"
    case .workloads: "sparkles"
    case .models: "shippingbox"
    case .cloudAI: "cloud"
    case .compare: "chart.bar.xaxis"
    case .resources: "cpu"
    case .apps: "square.grid.2x2"
    case .disk: "internaldrive"
    case .history: "clock"
    }
  }
  var available: Bool { [.overview, .workloads, .apps, .models].contains(self) }
}

struct Dashboard: View {
  let monitor: Monitor
  let status: StatusItemController
  @Environment(\.openWindow) private var open
  @Environment(\.openSettings) private var settings
  @State private var page = NavigationPage.overview
  @State private var sidebarVisible = true
  @State private var hovered: NavigationPage?
  private func section(_ title: String, _ pages: [NavigationPage]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(tr(title).uppercased()).tracking(1).font(Design.caption).foregroundStyle(Design.muted)
        .padding(.horizontal, 10).padding(.bottom, 6)
      ForEach(pages, id: \.self) { target in
        let selected = page == target
        Button {
          page = target
        } label: {
          HStack(spacing: 10) {
            Image(systemName: target.symbol).frame(width: 15).foregroundStyle(
              selected ? Design.mint : Design.secondary)
            Text(tr(target.rawValue)).lineLimit(1)
            Spacer()
            if !target.available { Image(systemName: "minus").font(.caption2) }
          }.padding(.horizontal, 10).frame(height: 28).contentShape(Rectangle())
            .foregroundStyle(selected ? Design.text : Design.secondary)
            .background(
              selected ? Design.selected : hovered == target ? Design.hover : .clear,
              in: .rect(cornerRadius: 6))
        }.buttonStyle(.plain).disabled(!target.available).opacity(target.available ? 1 : 0.6)
          .onHover { inside in hovered = inside && target.available ? target : nil }
          .help(tr(target.available ? target.rawValue : "notAvailableYet"))
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 18) {
      section("ai", [.overview, .workloads, .models, .cloudAI, .compare])
      section("system", [.resources, .apps, .disk, .history])
      Spacer(minLength: 4)
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 6) {
          Circle().fill(monitor.paused ? Design.muted : Design.mint).frame(width: 7, height: 7)
          Text(
            monitor.paused
              ? tr("paused")
              : tr("monitoring") + " · " + String(format: tr("every"), monitor.interval)
          )
          .font(Design.caption).foregroundStyle(Design.muted)
        }
        SettingsLink { Label(tr("settings"), systemImage: "gearshape") }.buttonStyle(.plain)
          .foregroundStyle(Design.secondary)
      }.padding(.horizontal, 10)
    }.padding(.horizontal, 10).padding(.top, 62).padding(.bottom, 18)
      .frame(width: 206).background(Design.sidebar)
  }

  private var toolbar: some View {
    HStack(spacing: 14) {
      Button {
        sidebarVisible.toggle()
      } label: {
        Image(systemName: "sidebar.left")
      }
      .buttonStyle(.plain).accessibilityLabel(tr("toggleSidebar")).help(tr("toggleSidebar"))
      Text(tr(page.rawValue)).fontWeight(.medium)
      Spacer()
      Button(tr(monitor.paused ? "resume" : "pause")) { monitor.toggle() }.buttonStyle(
        ActionStyle())
    }.foregroundStyle(Design.secondary).padding(.trailing, 16).padding(
      .leading, sidebarVisible ? 20 : 90
    )
    .frame(height: 52).background(WindowDragRegion().allowsHitTesting(true))
  }

  @ViewBuilder private func content(_ sample: SystemSnapshot) -> some View {
    switch page {
    case .overview: Overview(monitor: monitor, sample: sample)
    case .apps, .workloads: Applications(sample: sample, workloads: page == .workloads)
    case .models: LocalModels(monitor: monitor)
    default: EmptyView()
    }
  }

  var body: some View {
    HStack(spacing: 0) {
      if sidebarVisible {
        sidebar
        Design.line.frame(width: 1)
      }
      VStack(spacing: 0) {
        toolbar
        Design.line.frame(height: 1)
        GeometryReader { proxy in
          let margin: CGFloat = proxy.size.width < 780 ? 16 : Design.margin
          VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              Text(tr(page.rawValue)).font(Design.page).lineLimit(1).minimumScaleFactor(0.8)
              Spacer(minLength: 0)
              if let sample = monitor.sample {
                Text(deviceSummary(sample)).font(Design.detail).foregroundStyle(Design.secondary)
                  .lineLimit(1).minimumScaleFactor(0.8)
              }
            }
            if let sample = monitor.sample {
              content(sample).opacity(monitor.paused ? 0.7 : 1)
            } else {
              VStack(spacing: 20) {
                StateMessage(
                  symbol: monitor.paused ? "pause.fill" : "waveform.path.ecg",
                  title: tr(monitor.paused ? "paused" : "loading"))
                if !monitor.paused { ProgressView().controlSize(.small) }
              }
            }
          }.padding(.horizontal, margin).padding(.top, margin).padding(.bottom, 12)
        }
      }
    }.background(Design.window).foregroundStyle(Design.text).font(Design.body).tint(Design.mint)
      .ignoresSafeArea(.container, edges: .top).onAppear {
        status.openMain = { [open] in
          if let window = NSApp.windows.first(where: {
            $0.title == "AiMonit" && ($0.isVisible || $0.isMiniaturized)
          }) {
            window.makeKeyAndOrderFront(nil)
          } else {
            open(id: "main")
          }
        }
        status.settings = { [settings] in settings() }
      }
  }
}

private struct WindowDragRegion: NSViewRepresentable {
  final class DragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
  }
  func makeNSView(context: Context) -> NSView { DragView() }
  func updateNSView(_ view: NSView, context: Context) {}
}
