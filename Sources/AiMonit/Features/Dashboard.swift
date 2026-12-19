import SwiftUI

private struct Palette {
  let dark: Bool
  var base: Color { dark ? Color(red: 0.095, green: 0.115, blue: 0.11) : Color(white: 0.98) }
  var surface: Color { dark ? Color(red: 0.135, green: 0.16, blue: 0.15) : Color(white: 0.93) }
  var accent: Color {
    dark ? Color(red: 0.34, green: 0.88, blue: 0.76) : Color(red: 0, green: 0.41, blue: 0.34)
  }
}

private struct Status: View {
  let monitor: Monitor
  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(monitor.paused ? Color.orange : Color.mint).frame(width: 6, height: 6)
      Text(tr(monitor.paused ? "paused" : monitor.sample == nil ? "loading" : "monitoring"))
      if let date = monitor.sample?.date {
        Text(date.formatted(date: .omitted, time: .standard))
      }
    }.font(.caption).foregroundStyle(.secondary)
  }
}

private struct Pause: View {
  let monitor: Monitor
  var body: some View {
    Button(tr(monitor.paused ? "resume" : "pause")) { monitor.toggle() }
  }
}

private enum NavigationPage: String {
  case overview, workloads, models, apps
}

struct Dashboard: View {
  let monitor: Monitor
  let status: StatusItemController
  @Environment(\.openWindow) private var open
  @Environment(\.openSettings) private var settings
  @Environment(\.colorScheme) private var scheme
  @State private var page = NavigationPage.overview
  private func destination(_ key: NavigationPage, _ symbol: String) -> some View {
    Button {
      page = key
    } label: {
      Label(tr(key.rawValue), systemImage: symbol).font(.body.weight(.medium)).frame(
        maxWidth: .infinity, alignment: .leading
      ).padding(8)
        .foregroundStyle(page == key ? colors.accent : Color.primary)
        .background(colors.accent.opacity(page == key ? 0.18 : 0), in: .rect(cornerRadius: 7))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(page == key ? .isSelected : [])
  }
  @ViewBuilder private func overview(_ snapshot: SystemSnapshot) -> some View {
    HStack(spacing: 20) {
      Footprint(sample: snapshot, compact: false)
      Divider()
      VStack(spacing: 15) {
        LabeledContent(tr("cpu"), value: percent(snapshot.ai.sum(\.cpu)))
        Divider()
        LabeledContent(
          tr("count"), value: snapshot.rows.isEmpty ? "—" : String(snapshot.groups.count))
      }.frame(width: 185)
    }.padding(16).background(colors.surface, in: .rect(cornerRadius: 10))
    RuntimeSummary(runtime: monitor.runtime, sample: snapshot, compact: false)
    HStack {
      Text(tr("resources")).font(.title3.bold())
      Spacer()
      Image(systemName: "info.circle").help(tr("semantics"))
    }
    Activity(
      runtime: monitor.runtime, pressure: monitor.pressure, history: monitor.history,
      sample: snapshot
    )
    .padding().background(
      colors.surface, in: .rect(cornerRadius: 10))
    Text(tr("top")).font(.title3.bold())
  }

  private var colors: Palette { Palette(dark: scheme == .dark) }

  var body: some View {
    NavigationSplitView {
      VStack(alignment: .leading, spacing: 5) {
        Text(tr("ai").uppercased()).font(.caption.bold()).foregroundStyle(.secondary).padding(8)
        destination(.overview, "gauge.with.dots.needle.50percent")
        destination(.workloads, "waveform.path.ecg")
        destination(.models, "cube")
        Text(tr("system").uppercased()).font(.caption.bold()).foregroundStyle(.secondary).padding(8)
        destination(.apps, "square.grid.2x2")
        Spacer()
      }.padding(12).background(colors.surface).navigationSplitViewColumnWidth(205)
        .safeAreaInset(edge: .bottom) {
          VStack(alignment: .leading, spacing: 14) {
            Status(monitor: monitor)
            SettingsLink { Label(tr("settings"), systemImage: "gearshape") }.buttonStyle(.plain)
          }.frame(maxWidth: .infinity, alignment: .leading).padding()
        }
    } detail: {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text(tr(page.rawValue)).font(.largeTitle.bold())
          Spacer()
          if let snapshot = monitor.sample {
            Text(
              bytes(snapshot.total) + " · " + String(ProcessInfo.processInfo.activeProcessorCount)
                + " "
                + tr("cores")
            )
            .foregroundStyle(.secondary)
          }
        }
        if let snapshot = monitor.sample {
          if page == .models {
            LocalModels(monitor: monitor)
          } else if page == .apps {
            Applications(sample: snapshot)
            Coverage(sample: snapshot)
          } else {
            ScrollView {
              VStack(alignment: .leading, spacing: 13) {
                if page != .workloads {
                  overview(snapshot)
                }
                Groups(sample: snapshot, compact: page == .overview)
                Coverage(sample: snapshot)
              }
            }
          }
        } else {
          Waiting(monitor: monitor)
        }
      }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.base).toolbar { Pause(monitor: monitor) }
    }.tint(colors.accent).navigationTitle("AiMonit").onAppear {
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

private struct Waiting: View {
  let monitor: Monitor
  var body: some View {
    if monitor.paused { Text(tr("paused")) } else { ProgressView(tr("loading")) }
  }
}

private struct Coverage: View {
  let sample: SystemSnapshot
  var body: some View {
    HStack {
      if sample.rows.isEmpty {
        Text(tr("failed"))
      } else if sample.missing > 0 || sample.rows.contains(where: { $0.memory == nil }) {
        Text(tr("partialShort")).help(tr("partial"))
      }
      Image(systemName: "info.circle").help(tr("coverage"))
    }.font(.callout).foregroundStyle(.secondary)
  }
}

private struct Footprint: View {
  let sample: SystemSnapshot
  let compact: Bool
  var body: some View {
    let ai = sample.ai
    let memory = ai.sum(\.memory)
    let local = sample.groups.filter { $0.id.kind == .local }.flatMap(\.rows).sum(\.memory)
    let other = sample.groups.filter { $0.id.kind != .local }.flatMap(\.rows).sum(\.memory)
    VStack(alignment: .leading, spacing: 10) {
      Text(tr("memory").uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(bytes(memory, estimated: true)).font(
          .system(size: compact ? 24 : 32, weight: .semibold))
        if let value = memory.value, sample.total > 0 {
          Text((memory.partial ? "≥ " : "") + percent(Double(value) / Double(sample.total))).font(
            .callout
          ).foregroundStyle(
            .secondary)
        }
      }
      if let memory = memory.value, sample.total > 0 {
        GeometryReader { geo in
          let scale = geo.size.width / CGFloat(max(sample.total, memory))
          ZStack(alignment: .leading) {
            Capsule().fill(.secondary.opacity(0.2))
            HStack(spacing: 0) {
              Rectangle().fill(.tint).frame(width: CGFloat(local.value ?? 0) * scale)
              Rectangle().fill(.tint.opacity(0.55)).frame(width: CGFloat(other.value ?? 0) * scale)
            }.clipShape(Capsule())
          }
        }.frame(height: 6).accessibilityHidden(true)
        if !compact {
          HStack {
            Text(tr("local") + (" " + bytes(local, estimated: true))).foregroundStyle(.tint)
            Text(tr("connected") + (" " + bytes(other, estimated: true)))
          }.font(.caption)
        }
      }

    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct Groups: View {
  let sample: SystemSnapshot
  let compact: Bool
  var body: some View {
    if sample.groups.isEmpty {
      Label(tr(sample.rows.isEmpty ? "failed" : "empty"), systemImage: "waveform.path.ecg")
        .foregroundStyle(.secondary).padding(.vertical, 8)
    } else {
      if !compact { Headers(ai: true) }
      ForEach(sample.groups.prefix(compact ? 3 : sample.groups.count)) { group in
        if !compact {
          ProcessGroup(name: group.id.name, rows: group.rows, kind: group.id.kind)
        } else {
          HStack {
            AppIcon(owner: group.rows.first?.owner)
            Text(group.id.name).fontWeight(.medium)
            Spacer()
            Text(tr(group.id.kind.rawValue)).foregroundStyle(.secondary)

            Text(bytes(group.rows.sum(\.memory))).frame(width: 90, alignment: .trailing)
          }.monospacedDigit().accessibilityElement(children: .combine)
        }
      }
    }
  }
}

struct Popover: View {
  let monitor: Monitor
  unowned let status: StatusItemController
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let colors = Palette(dark: scheme == .dark)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(colors.accent)
        VStack(alignment: .leading) {
          Text("AiMonit").bold()
          Status(monitor: monitor)
        }
      }
      Divider()
      if let snapshot = monitor.sample {
        HStack {
          Footprint(sample: snapshot, compact: true)
          VStack {
            Text(snapshot.rows.isEmpty ? "—" : String(snapshot.groups.count)).font(.title2)
            Text(tr("count")).font(.caption)
          }
        }
        RuntimeSummary(runtime: monitor.runtime, sample: snapshot, compact: true)
        Divider()
        HStack {
          metric("CPU", percent(snapshot.cpu))
          metric(
            tr("ram"), snapshot.used.map { percent(Double($0) / Double(snapshot.total)) } ?? "—")
          metric("GPU", "—")
          metric(tr("battery"), percent(snapshot.battery))
        }
        Divider()
        Text(tr("top").uppercased()).font(.caption.bold()).foregroundStyle(.secondary)
        Groups(sample: snapshot, compact: true)
        if snapshot.missing > 0 || snapshot.rows.contains(where: { $0.memory == nil }) {
          Label(tr("partialShort"), systemImage: "info.circle").font(.caption).foregroundStyle(
            .secondary
          ).help(tr("partial"))
        }
      } else {
        Waiting(monitor: monitor)
      }
      Divider()
      HStack {
        Button(action: status.showMain) {
          Text(tr("open")).fontWeight(.medium).padding(.horizontal, 16).padding(.vertical, 7)
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
            .background(colors.accent, in: .rect(cornerRadius: 8))
        }.buttonStyle(.plain)
        Pause(monitor: monitor)
        Spacer()
        Button {
          status.close()
          NSApp.activate(ignoringOtherApps: true)
          status.settings?()
        } label: {
          Image(systemName: "gearshape").accessibilityLabel(tr("settings"))
        }
      }.controlSize(.large)
    }.padding(16).frame(width: 365).background(colors.base).tint(colors.accent)
  }

  private func metric(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).bold().monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
