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
  let workloads: Bool
  @State private var search = ""
  @State private var raw = false
  @State private var selected: String?
  @State private var hovered: String?
  @State private var expanded = Set<String>()
  private func matches(_ row: ProcessSample) -> Bool {
    search.isEmpty || row.name.localizedCaseInsensitiveContains(search)
      || String(row.id.pid).contains(search)
  }
  var body: some View {
    let groups =
      workloads || raw
      ? []
      : sample.applications.filter {
        search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
          || $0.rows.contains(where: matches)
      }
    let ai =
      workloads
      ? sample.groups.filter {
        search.isEmpty || $0.id.name.localizedCaseInsensitiveContains(search)
          || $0.rows.contains(where: matches)
      } : []
    let rows = raw && !workloads ? sample.rows.filter(matches) : []
    let visibleRows = workloads ? ai.count : groups.count
    let childRows =
      expanded.isEmpty
      ? 0
      : (workloads
        ? ai.reduce(0) { $0 + (expanded.contains($1.id.name) ? $1.rows.count : 0) }
        : groups.reduce(0) { $0 + (expanded.contains($1.id) ? $1.rows.count : 0) })
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 12) {
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(Design.muted)
          TextField(tr("search"), text: $search).textFieldStyle(.plain)
          if !search.isEmpty {
            Button {
              search = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).accessibilityLabel(tr("clear"))
          }
        }.padding(.horizontal, 10).frame(height: 30).background(
          Design.surface, in: .rect(cornerRadius: 6)
        ).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Design.line))
        if !workloads {
          Picker("", selection: $raw) {
            Text(tr("apps")).tag(false)
            Text(tr("process")).tag(true)
          }.pickerStyle(.segmented).fixedSize().accessibilityLabel(tr("type"))
        }
      }
      if workloads ? ai.isEmpty : raw ? rows.isEmpty : groups.isEmpty {
        StateMessage(
          symbol: search.isEmpty ? "sparkles" : "magnifyingglass",
          title: tr(search.isEmpty ? sample.rows.isEmpty ? "failed" : "empty" : "noMatches"),
          detail: tr(search.isEmpty ? "emptyHelp" : "searchHelp"))
      } else if raw && !workloads {
        Table(rows) {
          TableColumn(tr("process"), value: \.name)
          TableColumn("PID") { Text(String($0.id.pid)) }.width(70)
          TableColumn("CPU") { Text(percent($0.cpu)) }.width(85)
          TableColumn(tr("ram")) { Text(bytes($0.memory)) }.width(110)
        }
      } else {
        VStack(spacing: 0) {
          line(tr("app"), "CPU", tr("memoryHeader"), tr(workloads ? "type" : "process"))
            .font(Design.caption).foregroundStyle(Design.muted).frame(height: 32)
          ScrollView {
            LazyVStack(spacing: 0) {
              if workloads {
                ForEach(ai) { group in
                  groupRow(group.id.name, group.id.name, group.rows, group.id.kind)
                }
              } else {
                ForEach(groups) { group in
                  groupRow(group.id, group.name, group.rows, nil)
                }
              }
            }
          }.frame(maxHeight: CGFloat(visibleRows * 37 + childRows * 33))
        }.surface()
      }
      HStack(alignment: .top) {
        if sample.missing > 0 || sample.rows.contains(where: { $0.memory == nil }) {
          Label(tr("partialShort"), systemImage: "circle.fill").foregroundStyle(Design.warning)
            .help(tr("partial"))
        }
        Text(tr("coverage")).foregroundStyle(Design.muted)
      }.font(Design.detail)
    }
  }

  private func line(_ name: String, _ cpu: String, _ memory: String, _ state: String) -> some View {
    HStack(spacing: 12) {
      Text(name).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      values(cpu, memory, state)
    }.padding(.horizontal, 14)
  }

  @ViewBuilder private func values(_ cpu: String, _ memory: String, _ state: String) -> some View {
    Text(cpu).frame(width: 74, alignment: .trailing)
    Text(memory).frame(width: 106, alignment: .trailing)
    Text(state).frame(width: 90, alignment: .leading)
  }

  @ViewBuilder private func groupRow(
    _ key: String, _ name: String, _ rows: [ProcessSample], _ kind: WorkloadKind?
  ) -> some View {
    let open = expanded.contains(key)
    let memory = rows.sum(\.memory)
    let cpu = rows.sum(\.cpu)
    Design.line.frame(height: 1)
    Button {
      selected = key
      if open { expanded.remove(key) } else { expanded.insert(key) }
    } label: {
      HStack(spacing: 12) {
        Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2).foregroundStyle(
          Design.secondary
        ).frame(width: 8)
        AppIcon(owner: rows.first?.owner)
        Text(name).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 0)
        Text(percent(cpu)).frame(width: 74, alignment: .trailing)
        Text(bytes(memory, estimated: true)).frame(width: 106, alignment: .trailing)
        HStack(spacing: 5) {
          if memory.partial || cpu.partial {
            Circle().fill(Design.warning).frame(width: 6, height: 6).help(tr("partial"))
          }
          Text(kind.map { tr($0.rawValue) + " · " + String(rows.count) } ?? String(rows.count))
            .lineLimit(1).minimumScaleFactor(0.8)
        }.font(Design.detail).foregroundStyle(Design.secondary).frame(
          width: 90, alignment: .leading)
      }.padding(.horizontal, 14).frame(height: 36).monospacedDigit().contentShape(Rectangle())
        .background(selected == key ? Design.selected : hovered == key ? Design.hover : .clear)
    }.buttonStyle(.plain).onHover { hovered = $0 ? key : nil }.help(rows.first?.owner?.path ?? name)
      .accessibilityAddTraits(selected == key ? .isSelected : [])
      .accessibilityValue(tr(open ? "expanded" : "collapsed"))
    if open {
      ForEach(rows) { row in
        Design.line.frame(height: 1).padding(.leading, 66)
        line(row.name, percent(row.cpu), bytes(row.memory), "PID " + String(row.id.pid))
          .padding(.leading, 54).frame(height: 32).font(Design.detail).monospacedDigit()
          .foregroundStyle(Design.secondary)
      }
    }
  }
}
