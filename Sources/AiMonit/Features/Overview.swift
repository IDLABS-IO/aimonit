import SwiftUI

struct AttributionBar: View {
  let local: Double
  let connected: Double
  var body: some View {
    GeometryReader { geo in
      let scale = geo.size.width / max(1, local + connected)
      HStack(spacing: 0) {
        Rectangle().fill(Design.mint).frame(width: local * scale)
        Rectangle().fill(Design.cloud).frame(width: connected * scale)
      }
    }.background(Design.line).clipShape(Capsule()).accessibilityHidden(true)
  }
}

struct Footprint: View {
  let sample: SystemSnapshot
  var compact = false
  let count: Int?
  var body: some View {
    let local = sample.groups.filter { $0.id.kind == .local }.flatMap(\.rows).sum(\.memory)
    let other = sample.groups.filter { $0.id.kind != .local }.flatMap(\.rows).sum(\.memory)
    let memory = sample.ai.sum(\.memory)
    let total = Double(max(1, sample.total))
    VStack(alignment: .leading, spacing: compact ? 8 : 12) {
      Text(tr(compact ? "memory" : "footprint").uppercased()).font(Design.caption).foregroundStyle(
        Design.muted)
      HStack(alignment: .lastTextBaseline, spacing: 10) {
        Text(bytes(memory, estimated: true)).font(
          compact ? .system(size: 24, weight: .semibold) : Design.primaryMetric
        ).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        if compact {
          Spacer(minLength: 0)
          number(sample.rows.isEmpty ? nil : sample.groups.count, "loads")
          number(count, "modelsLoaded")
        } else {
          Text(tr("attributed")).font(Design.detail).foregroundStyle(Design.secondary)
        }
      }
      if !compact {
        let share =
          memory.value.map {
            (memory.partial ? "≥ " : "≈ ") + percent(Double($0) / total) + " " + tr("of") + " "
              + bytes(sample.total) + " · "
          } ?? ""
        Text(share + tr("estimateNote")).font(Design.detail).foregroundStyle(Design.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      AttributionBar(
        local: Double(local.value ?? 0) / total, connected: Double(other.value ?? 0) / total
      ).frame(height: compact ? 8 : 10)
      if !compact {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 15) { legend(local, other) }
          VStack(alignment: .leading, spacing: 5) { legend(local, other) }
        }
        Legend(key: "otherUnavailable", color: Design.other).help(tr("semantics"))
      }
    }.accessibilityElement(children: .combine)
  }

  @ViewBuilder private func legend(_ local: ProcessTotal<UInt64>, _ other: ProcessTotal<UInt64>)
    -> some View
  {
    Legend(key: "localAI", color: Design.mint, value: bytes(local))
    Legend(key: "connected", color: Design.cloud, value: bytes(other))
  }

  private func number(_ number: Int?, _ key: String) -> some View {
    VStack(alignment: .trailing, spacing: 2) {
      Text(number?.formatted() ?? "—").font(.system(size: 16, weight: .semibold))
      Text(tr(key)).font(Design.caption).foregroundStyle(Design.muted)
    }
  }
}

private struct Legend: View {
  let key: String
  let color: Color
  var value: String?
  var body: some View {
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(tr(key)).foregroundStyle(Design.secondary)
      if let value { Text(value).fontWeight(.medium) }
    }.font(Design.detail).fixedSize()
  }
}

struct Overview: View {
  let monitor: Monitor
  let sample: SystemSnapshot
  @State private var coverage = false
  private var runtime: LocalRuntime { monitor.runtime }
  private var summary: String {
    if let current = runtime.active { return current.name + " · " + tr("testing") }
    if sample.rows.isEmpty { return tr("failed") }
    if sample.groups.isEmpty { return tr("empty") }
    return tr("count") + " · " + String(sample.groups.count)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Design.gap) {
        HStack {
          Text(summary).foregroundStyle(Design.secondary).lineLimit(1)
          Spacer()
          MonitoringLabel(monitor: monitor)
        }
        if sample.groups.isEmpty {
          StateMessage(
            symbol: "sparkles", title: tr(sample.rows.isEmpty ? "failed" : "empty"),
            detail: tr("emptyHelp"))
        }
        GeometryReader { geo in
          HStack(spacing: 0) {
            Footprint(sample: sample, count: runtime.loaded?.count).padding(20).frame(
              width: geo.size.width * 0.61, alignment: .leading)
            Design.line.frame(width: 1)
            VStack(spacing: 0) {
              metric("cpu", percent(sample.ai.sum(\.cpu)), tr("cpuNote"))
              Design.line.frame(height: 1)
              metric("count", sample.rows.isEmpty ? "—" : sample.groups.count.formatted(), kinds)
              Design.line.frame(height: 1)
              metric("loadedLocal", runtime.loaded?.count.formatted() ?? "—", modelNames)
            }
          }.surface()
        }.frame(height: 232)
        usage
        attribution
        VStack(alignment: .leading, spacing: 12) {
          Text(tr("activity")).font(Design.section)
          if monitor.history.count < 2 {
            StateMessage(symbol: "clock", title: tr("historyEmpty"), detail: tr("historyHelp"))
          } else {
            Activity(
              runtime: runtime, pressure: monitor.pressure, history: monitor.history, sample: sample
            )
            .padding(Design.inset).surface()
          }
        }
      }.padding(.bottom, 16)
    }.padding(.top, -12)
  }

  private var kinds: String {
    [WorkloadKind.local, .cloud, .hybrid].map { kind in
      String(sample.groups.filter { $0.id.kind == kind }.count) + " "
        + tr(kind.rawValue).lowercased()
    }.joined(separator: " · ")
  }

  private var modelNames: String {
    guard let loaded = runtime.loaded, !loaded.isEmpty else {
      return "Ollama · " + runtime.status.label
    }
    return loaded.map(\.name).joined(separator: ", ")
  }

  private func metric(_ key: String, _ value: String, _ note: String) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(tr(key)).font(Design.detail).foregroundStyle(Design.secondary)
        Text(note).font(Design.caption).foregroundStyle(Design.muted).lineLimit(2).help(note)
      }
      Spacer(minLength: 4)
      Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.7)
    }.padding(.horizontal, 16).frame(maxHeight: .infinity)
  }

  private var usage: some View {
    let last = runtime.sessions.last?.result
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("usage")).font(Design.section)
        if let date = runtime.sessions.last?.start {
          Text(date.formatted(date: .omitted, time: .shortened)).font(Design.detail)
            .foregroundStyle(Design.muted)
        }
        Spacer()
        Button(tr("coverageLink") + " →") { coverage.toggle() }.buttonStyle(.plain).foregroundStyle(
          Design.mint
        )
        .popover(isPresented: $coverage) {
          VStack(alignment: .leading, spacing: 10) {
            Text(tr("coverageLink")).font(Design.section)
            if sample.missing > 0 || sample.rows.contains(where: { $0.memory == nil }) {
              Text(tr("partial")).foregroundStyle(Design.secondary)
            }
            Text(tr("semantics"))
            Text(tr("inferenceHelp"))
          }.padding(20).frame(width: 340)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 0) {
          tokenCells(last)
          Design.line.frame(width: 1)
          otherCells(last)
        }.frame(minWidth: 760)
        VStack(spacing: 0) {
          HStack(spacing: 0) { tokenCells(last) }
          Design.line.frame(height: 1)
          HStack(spacing: 0) { otherCells(last) }
        }
      }.surface()
      Label(tr("usageNote"), systemImage: "info.circle").font(Design.detail).foregroundStyle(
        Design.muted
      ).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private func tokenCells(_ last: OllamaGenerationResponse?) -> some View {
    cell("localInput", last?.inputTokens?.formatted(), "tokens")
    Design.line.frame(width: 1)
    cell("localOutput", last?.outputTokens?.formatted(), "tokens")
    Design.line.frame(width: 1)
    cell("cloudInput", nil, "unavailable")
  }
  @ViewBuilder private func otherCells(_ last: OllamaGenerationResponse?) -> some View {
    cell("cloudOutput", nil, "unavailable")
    Design.line.frame(width: 1)
    cell("localInference", last?.generationDuration.map { seconds($0) }, "generation")
    Design.line.frame(width: 1)
    cell("cost", nil, "unavailable")
  }
  private func cell(_ key: String, _ value: String?, _ source: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(tr(key)).font(Design.detail).foregroundStyle(Design.secondary)
      Text(value ?? "—").font(.system(size: 22, weight: .semibold)).monospacedDigit()
        .foregroundStyle(value == nil ? Design.muted : Design.text)
      Text(tr(value == nil && source != "unavailable" ? "noTest" : source)).font(Design.caption)
        .foregroundStyle(Design.muted)
    }.lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 14).frame(
      maxWidth: .infinity, minHeight: 100, alignment: .leading)
  }

  private var attribution: some View {
    let local = sample.groups.filter { $0.id.kind == .local }.flatMap(\.rows)
    let cloud = sample.groups.filter { $0.id.kind != .local }.flatMap(\.rows)
    let total = Double(max(sample.total, 1))
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(tr("attribution")).font(Design.section)
        Spacer()
        Legend(key: "localAI", color: Design.mint)
        Legend(key: "connected", color: Design.cloud)
      }
      VStack(spacing: 0) {
        resource(
          "CPU", local.sum(\.cpu).value, cloud.sum(\.cpu).value, percent(sample.cpu),
          tr("cpu") + " " + percent(sample.ai.sum(\.cpu)))
        resource(
          tr("ram"), local.sum(\.memory).value.map { Double($0) / total },
          cloud.sum(\.memory).value.map { Double($0) / total },
          bytes(sample.used) + " / " + bytes(sample.total),
          tr("pressure") + " · " + tr(monitor.pressure), Design.pressure(monitor.pressure))
        resource("GPU", nil, nil, "—", tr("gpuHelp"))
      }.padding(.vertical, 4).surface()
      Label(tr("barsHelp"), systemImage: "info.circle").font(Design.detail).foregroundStyle(
        Design.muted
      ).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func resource(
    _ label: String, _ local: Double?, _ cloud: Double?, _ value: String, _ note: String,
    _ alert: Color? = nil
  ) -> some View {
    HStack(spacing: 12) {
      Text(label).frame(width: 95, alignment: .leading)
      AttributionBar(local: local ?? 0, connected: cloud ?? 0).frame(height: 8)
      VStack(alignment: .trailing, spacing: 3) {
        Text(value).monospacedDigit()
        Text(note).font(Design.caption).foregroundStyle(alert ?? Design.muted)
      }.frame(width: 205, alignment: .trailing)
    }.padding(.horizontal, 16).frame(height: 54).help(tr("semantics"))
  }
}
