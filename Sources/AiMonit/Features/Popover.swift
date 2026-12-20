import SwiftUI

struct Popover: View {
  let monitor: Monitor
  let status: StatusItemController
  private var runtime: LocalRuntime { monitor.runtime }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Image(systemName: "waveform.path.ecg").foregroundStyle(Design.mint).frame(
          width: 28, height: 28
        ).background(Design.teal, in: .rect(cornerRadius: 7))
        VStack(alignment: .leading, spacing: 2) {
          Text("AiMonit").font(.headline)
          MonitoringLabel(monitor: monitor, compact: true)
        }
        Spacer()
      }.padding(.horizontal, 15).frame(height: 56)
      Design.line.frame(height: 1)
      if let sample = monitor.sample {
        VStack(spacing: 0) {
          VStack(alignment: .leading, spacing: 9) {
            Footprint(sample: sample, compact: true, count: runtime.loaded?.count)
            if let active = runtime.active {
              Label(active.name + " · " + tr("testing"), systemImage: "waveform").foregroundStyle(
                Design.mint
              ).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(
                Design.teal, in: .rect(cornerRadius: 8))
            } else {
              Text(inferenceStatus).font(Design.caption).foregroundStyle(Design.muted).fixedSize(
                horizontal: false, vertical: true)
            }
          }.padding(.horizontal, 15).padding(.vertical, 12)
          Design.line.frame(height: 1)
          HStack(spacing: 10) {
            metric("CPU", sample.cpu)
            metric(
              tr("ram"), sample.used.map { Double($0) / Double(max(1, sample.total)) },
              Design.pressure(monitor.pressure))
            metric("GPU", nil).help(tr("gpuHelp"))
            metric(tr("battery"), sample.battery)
          }.padding(.horizontal, 15).padding(.vertical, 12)
          Design.line.frame(height: 1)
          VStack(alignment: .leading, spacing: 9) {
            Text(tr("top").uppercased()).font(Design.caption).foregroundStyle(Design.muted)
            if sample.groups.isEmpty {
              Text(tr(sample.rows.isEmpty ? "failed" : "empty")).font(Design.detail)
            }
            ForEach(sample.groups.prefix(3)) { group in
              HStack(spacing: 9) {
                AppIcon(owner: group.rows.first?.owner)
                Text(group.id.name).lineLimit(1)
                Spacer()
                Text(tr(group.id.kind.rawValue)).font(Design.caption).foregroundStyle(Design.muted)
                Text(bytes(group.rows.sum(\.memory), estimated: true)).monospacedDigit()
                  .foregroundStyle(Design.secondary).frame(width: 96, alignment: .trailing)
              }
            }
          }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
        }.opacity(monitor.paused ? 0.65 : 1)
      } else {
        ProgressView().padding()
      }
      Design.line.frame(height: 1)
      HStack(spacing: 8) {
        Button(action: status.showMain) { Text(tr("open")).frame(maxWidth: .infinity) }.buttonStyle(
          ActionStyle(primary: true))
        Button {
          monitor.toggle()
        } label: {
          Text(tr(monitor.paused ? "resume" : "pause")).frame(maxWidth: .infinity)
        }.buttonStyle(ActionStyle())
        Button {
          status.close()
          NSApp.activate(ignoringOtherApps: true)
          status.settings?()
        } label: {
          Image(systemName: "gearshape").frame(width: 24)
        }.buttonStyle(.plain).accessibilityLabel(tr("settings")).help(tr("settings"))
      }.padding(12)
    }.frame(width: 360).fixedSize(horizontal: false, vertical: true).font(Design.body)
      .foregroundStyle(Design.text).background(Design.sidebar).tint(Design.mint)
  }

  private var inferenceStatus: String {
    if monitor.paused { return tr("paused") }
    if runtime.loaded == nil { return "Ollama · " + runtime.status.label }
    if let last = runtime.sessions.last {
      return tr("lastTest") + " · " + last.name + " · " + speed(last.result)
    }
    return tr("notObserved")
  }

  private func metric(_ key: String, _ value: Double?, _ alert: Color? = nil) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(key.uppercased()).font(Design.caption).foregroundStyle(Design.muted)
      Text(value?.formatted(.percent.precision(.fractionLength(0))) ?? "—").font(.headline)
        .monospacedDigit().foregroundStyle(alert ?? Design.text)
      GeometryReader { geo in
        Capsule().fill(Design.line).overlay(alignment: .leading) {
          if let value {
            Capsule().fill(alert ?? Design.mint).frame(
              width: geo.size.width * min(1, max(0, value)))
          }
        }
      }.frame(height: 4)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
