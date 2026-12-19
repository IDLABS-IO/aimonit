import SwiftUI

@MainActor private let icons: NSCache<NSString, NSImage> = {
  let cache = NSCache<NSString, NSImage>()
  cache.countLimit = 96
  return cache
}()

struct AppIcon: View {
  let owner: ProcessOwner?
  var body: some View {
    imageContent().frame(width: 22, height: 22).accessibilityHidden(true)
  }
  @ViewBuilder private func imageContent() -> some View {
    if let owner {
      Image(nsImage: icon(owner.path)).resizable()
    } else {
      Image(systemName: "terminal").foregroundStyle(.secondary)
    }
  }
  private func icon(_ path: String) -> NSImage {
    if let image = icons.object(forKey: path as NSString) { return image }
    let image = NSWorkspace.shared.icon(forFile: path)
    icons.setObject(image, forKey: path as NSString)
    return image
  }
}

struct Applications: View {
  let sample: SystemSnapshot
  @State private var search = ""
  @State private var raw = false
  var body: some View {
    HStack {
      TextField(tr("search"), text: $search)
      Picker("", selection: $raw) {
        Text(tr("apps")).tag(false)
        Text(tr("process")).tag(true)
      }.pickerStyle(.segmented).fixedSize()
    }
    if raw {
      Table(sample.rows.filter(matches)) {
        TableColumn(tr("process"), value: \.name)
        TableColumn("PID") { Text(String($0.id.pid)) }.width(65)
        TableColumn("CPU") { Text(percent($0.cpu)) }.width(85)
        TableColumn(tr("ram")) { Text(bytes($0.memory)) }.width(110)
      }
    } else {
      Headers(ai: false)
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(
            sample.applications.filter {
              search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                || $0.rows.contains(where: matches)
            }
          ) { app in
            ProcessGroup(name: app.name, rows: app.rows, kind: nil)
            Divider()
          }
        }
      }
    }
  }
  private func matches(_ row: ProcessSample) -> Bool {
    search.isEmpty || row.name.localizedCaseInsensitiveContains(search)
      || String(row.id.pid).contains(search)
  }
}

struct Headers: View {
  let ai: Bool
  var body: some View {
    HStack {
      Text(tr("app"))
      Spacer()
      if ai { Text(tr("type")).frame(width: 90) }
      Text(tr("process")).frame(width: 75)
      Text("CPU").frame(width: 75, alignment: .trailing)
      Text(tr("ram") + " ≈").frame(width: 100, alignment: .trailing)
    }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
  }
}

struct ProcessGroup: View {
  let name: String
  let rows: [ProcessSample]
  let kind: WorkloadKind?
  var body: some View {
    DisclosureGroup {
      ForEach(rows) { row in
        HStack {
          Text(row.name).lineLimit(1).truncationMode(.middle)
          Spacer()
          Text("PID " + String(row.id.pid)).font(.caption).frame(width: 75)
          Text(percent(row.cpu)).frame(width: 75, alignment: .trailing)
          Text(bytes(row.memory)).frame(width: 100, alignment: .trailing)
        }.font(.callout).foregroundStyle(.secondary).padding(.vertical, 3)
      }
    } label: {
      HStack {
        AppIcon(owner: rows.first?.owner)
        VStack(alignment: .leading) {
          Text(name).fontWeight(.medium).lineLimit(1)
          if kind != nil {
            Text(
              tr("detected")
                + ((rows.first?.owner?.name).flatMap { $0 == name ? nil : " · " + $0 } ?? "")
            ).font(.caption).foregroundStyle(.secondary)
          }
        }.help(rows.first?.owner?.path ?? name)
        Spacer()
        if let kind { Text(tr(kind.rawValue)).frame(width: 90) }
        Text(String(rows.count)).frame(width: 75)
        Text(percent(rows.sum(\.cpu))).frame(width: 75, alignment: .trailing)
        Text(bytes(rows.sum(\.memory))).frame(width: 100, alignment: .trailing)
      }
    }.monospacedDigit()
  }
}
