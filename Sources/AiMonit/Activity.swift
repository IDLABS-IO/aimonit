import Charts
import SwiftUI

struct Reading: Identifiable {
  let id: Date
  let ai: Double?
  let cpu: Double?
  let memory: Double?
  let aiSeries: Date
  let cpuSeries: Date
  let memorySeries: Date

  init(_ sample: Sample, previous: Self? = nil) {
    id = sample.date
    let footprint = sample.ai.sum(\.memory)
    ai = sample.total == 0 || footprint.partial ? nil : footprint.value.map { Double($0) / Double(sample.total) }
    cpu = sample.cpu
    memory = sample.total == 0 ? nil : sample.used.map { Double($0) / Double(sample.total) }
    // A missing value ends only its own line, leaving other series continuous.
    aiSeries = previous?.ai == nil ? id : previous?.aiSeries ?? id
    cpuSeries = previous?.cpu == nil ? id : previous?.cpuSeries ?? id
    memorySeries = previous?.memory == nil ? id : previous?.memorySeries ?? id
  }
}

struct Activity: View {
  let runtime: LocalRuntime
  let pressure: String
  let history: [Reading]
  let sample: Sample
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("CPU  " + percent(sample.cpu), systemImage: "circle.fill").foregroundStyle(.tint)
        Spacer()
        Label(
          tr("ram") + "  " + bytes(sample.used) + " / " + bytes(sample.total),
          systemImage: "circle.fill")
        Spacer()
        Text(tr("swap") + "  " + bytes(sample.swap))
      }.monospacedDigit().font(.callout.weight(.medium))
      let start = min(history.first?.id ?? sample.date, sample.date.addingTimeInterval(-60))
      let sessions = runtime.sessions + [runtime.active].compactMap { $0 }
      let upper = max(1, history.compactMap(\.ai).max() ?? 1)
      Chart {
        ForEach(sessions) { session in
          if session.start <= sample.date && (session.end ?? sample.date) >= start {
            RectangleMark(
              xStart: .value("Start", max(start, session.start)),
              xEnd: .value("End", min(session.end ?? sample.date, sample.date)),
              yStart: .value("Low", 0.0), yEnd: .value("High", upper)
            )
            .foregroundStyle(Color.mint.opacity(0.2)).accessibilityLabel(session.name)
            RuleMark(x: .value("Time", max(session.start, start))).foregroundStyle(
              Color.mint.opacity(0.7)
            ).accessibilityLabel(session.name)
          }
        }
        ForEach(runtime.events) { event in
          if event.date >= start && event.date <= sample.date {
            RuleMark(x: .value("Time", event.date)).foregroundStyle(
              event.loaded ? Color.teal : Color.orange
            )
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).accessibilityLabel(
              event.name + " " + tr(event.loaded ? "loaded" : "unloaded"))
          }
        }
        ForEach(history) { point in
          if let ai = point.ai {
            LineMark(
              x: .value("Time", point.id), y: .value(tr("memory"), ai),
              series: .value("Metric", "AI-\(point.aiSeries.timeIntervalSinceReferenceDate)")
            )
            .foregroundStyle(Color.teal).lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 2]))
          }
          if let memory = point.memory {
            LineMark(
              x: .value("Time", point.id), y: .value(tr("ram"), memory),
              series: .value("Metric", "RAM-\(point.memorySeries.timeIntervalSinceReferenceDate)")
            )
            .foregroundStyle(Color.secondary)
          }
          if let cpu = point.cpu {
            LineMark(
              x: .value("Time", point.id), y: .value("CPU", cpu), series: .value("Metric", "CPU-\(point.cpuSeries.timeIntervalSinceReferenceDate)")
            )
            .foregroundStyle(.tint)
          }
        }
      }
      .chartYScale(domain: 0...upper)
      .chartXScale(
        domain: min(
          history.first?.id ?? sample.date, sample.date.addingTimeInterval(-60))...sample.date
      )
      .chartYAxis {
        AxisMarks(values: [0.0, upper / 2, upper]) { _ in
          AxisGridLine()
          AxisValueLabel(format: FloatingPointFormatStyle<Double>.Percent.percent)
        }
      }
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
          AxisValueLabel(format: .dateTime.hour().minute().second())
        }
      }
      .frame(height: 110)
      HStack {
        Text("┄  " + tr("memory")).foregroundStyle(.teal)
        Spacer()
        if let last = sessions.last, (last.end ?? sample.date) >= start {
          Text(tr("session") + " · " + last.name)
        }
        if let event = runtime.events.last, event.date >= start {
          Text(tr(event.loaded ? "loaded" : "unloaded") + " · " + event.name)
        }
      }.font(.caption).lineLimit(1).help(tr("timelineHelp"))
      if let session = runtime.sessions.last, let end = session.end, end >= start,
        let result = session.result
      {
        HStack {
          Text(tr("input") + " " + (result.prompt_eval_count?.formatted() ?? "—"))
          Text(tr("output") + " " + (result.eval_count?.formatted() ?? "—"))
          Spacer()
          Text(seconds(result.eval_duration) + " · " + speed(result))
        }.font(.caption).monospacedDigit()
      }
      HStack {
        Text("GPU  ·  " + tr("unavailable"))
        Spacer()
        let elevated = pressure == "warning" || pressure == "critical"
        HStack(spacing: 4) {
          if elevated { Image(systemName: "exclamationmark.triangle.fill") }
          Text(tr("pressure") + "  ·  " + tr(pressure))
        }
        .foregroundStyle(elevated ? Color(red: 229/255, green: 182/255, blue: 107/255) : .secondary)
      }.font(.caption).foregroundStyle(.secondary)
    }
  }
}
