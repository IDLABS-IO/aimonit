import Charts
import SwiftUI

struct Reading: Identifiable {
  let id: Date
  let cpu: Double?
  let memory: Double?
  init(_ sample: Sample) {
    id = sample.date
    cpu = sample.cpu
    memory = sample.used.map { Double($0) / Double(sample.total) }
  }
}

struct Activity: View {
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
      Chart(history) { point in
        if let memory = point.memory {
          LineMark(
            x: .value("Time", point.id), y: .value(tr("ram"), memory),
            series: .value("Metric", "RAM")
          )
          .foregroundStyle(Color.secondary)
        }
        if let cpu = point.cpu {
          LineMark(
            x: .value("Time", point.id), y: .value("CPU", cpu), series: .value("Metric", "CPU")
          )
          .foregroundStyle(.tint)
        }
      }
      .chartYScale(domain: 0...1)
      .chartXScale(
        domain: min(
          history.first?.id ?? sample.date, sample.date.addingTimeInterval(-60))...sample.date
      )
      .chartYAxis {
        AxisMarks(values: [0.0, 0.5, 1.0]) { _ in
          AxisGridLine()
          AxisValueLabel(format: FloatingPointFormatStyle<Double>.Percent.percent)
        }
      }
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
          AxisValueLabel(format: .dateTime.hour().minute().second())
        }
      }
      .frame(height: 105)
      HStack {
        Text("GPU  ·  " + tr("unavailable"))
        Spacer()
        Text(tr("pressure") + "  ·  " + tr(pressure))
      }.font(.caption).foregroundStyle(.secondary)
    }
  }
}
