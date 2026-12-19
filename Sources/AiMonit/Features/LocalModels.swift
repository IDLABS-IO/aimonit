import SwiftUI

enum OllamaInstallation {
  case app, commandLine, unknown

  @MainActor static func detect() -> Self {
    if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama") != nil
      || FileManager.default.fileExists(atPath: "/Applications/Ollama.app")
    {
      return .app
    }
    if ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"].contains(where: {
      FileManager.default.isExecutableFile(atPath: $0)
    }) {
      return .commandLine
    }
    return .unknown
  }
}

func speed(_ metrics: OllamaGenerationResponse?) -> String {
  guard let value = metrics?.tokensPerSecond else { return "—" }
  return value.formatted(.number.precision(.fractionLength(1))) + "\u{202F}" + tr("tokensSecond")
}

func seconds(_ ns: UInt64?) -> String {
  guard let ns else { return "—" }
  return (Double(ns) / 1e9).formatted(.number.precision(.fractionLength(0...6))) + "\u{202F}s"
}

extension RuntimeStatus {
  fileprivate var label: String {
    switch self {
    case .paused: tr("paused")
    case .connecting: tr("connecting")
    case .partial: tr("partialShort")
    case .online: tr("online")
    case .failed(let reason): tr(reason.rawValue)
    }
  }
}

struct RuntimeSummary: View {
  let runtime: LocalRuntime
  let sample: SystemSnapshot
  let compact: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("Ollama").fontWeight(.medium)
        Text(runtime.status.label).foregroundStyle(.secondary)
        Spacer()
        Text(tr("loaded") + "  " + (runtime.loaded?.count.formatted() ?? "—"))
      }
      HStack {
        if compact {
          let local = sample.groups.filter { $0.id.kind == .local }.flatMap(\.rows).sum(\.memory)
          Text(tr("localAI") + (" " + bytes(local, estimated: true)))
        }
        Spacer(minLength: 0)
        if let active = runtime.active {
          Text(tr("testing") + " · " + active.name).foregroundStyle(.tint)
        } else if let last = runtime.sessions.last {
          Text(tr("lastTest") + " · " + speed(last.result))
        } else if runtime.loaded != nil {
          Text(tr("unknownActivity")).foregroundStyle(.secondary)
        }
      }.lineLimit(1)
    }.font(.callout).monospacedDigit()
  }
}

struct LocalModels: View {
  let monitor: Monitor
  var runtime: LocalRuntime { monitor.runtime }
  @State private var installation = OllamaInstallation.unknown
  @State private var selection: OllamaModel?
  @State private var operation = ModelAction.inspect
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Image(systemName: "cube").font(.title2).foregroundStyle(.tint)
          VStack(alignment: .leading) {
            Text("Ollama" + (runtime.version.map { " · " + $0 } ?? "")).font(.headline)
            HStack {
              Text(runtime.status.label)
              if let date = runtime.updated {
                Text(date.formatted(date: .omitted, time: .standard))
              }
            }.foregroundStyle(.secondary)
          }
          Spacer()
          if runtime.refreshing { ProgressView().controlSize(.small) }
          Button(tr("refreshNow")) { runtime.refresh() }.disabled(
            runtime.stopped || runtime.refreshing || runtime.busy != nil)
        }.padding().background(.secondary.opacity(0.09), in: .rect(cornerRadius: 10))
        if runtime.loaded == nil && runtime.installed == nil {
          if runtime.failure != nil {
            unavailableRuntime
          }
        } else {
          if let action = runtime.busy {
            HStack {
              ProgressView().controlSize(.small)
              Text(tr(action.rawValue) + "…")
            }
          }
          if let error = runtime.actionError {
            Label(tr(error.rawValue), systemImage: "exclamationmark.triangle")
          }
          if runtime.excludedRemote { Text(tr("remoteHelp")).font(.caption) }
          section("loaded", models: runtime.loaded, isLoaded: true)
          section("installed", models: runtime.installed, isLoaded: false)
          Text(tr("runtimeMemoryHelp")).font(.callout).foregroundStyle(.secondary)
        }
        if !runtime.sessions.isEmpty || !runtime.events.isEmpty || runtime.active != nil {
          Divider()
          if let sample = monitor.sample {
            Text(tr("activity")).font(.headline)
            Activity(
              runtime: runtime, pressure: monitor.pressure, history: monitor.history, sample: sample
            )
            Text(tr("timelineHelp")).font(.caption).foregroundStyle(.secondary)
          }
          Text(tr("observations")).font(.title3.bold())
          ForEach(runtime.sessions.reversed()) { session in
            if let result = session.result {
              VStack(alignment: .leading, spacing: 6) {
                Text(
                  session.name + " · " + session.start.formatted(date: .omitted, time: .standard)
                ).bold()
                HStack {
                  Text(tr("input") + " " + (result.inputTokens?.formatted() ?? "—"))
                  Text(tr("output") + " " + (result.outputTokens?.formatted() ?? "—"))
                  Spacer()
                  Text(speed(result)).foregroundStyle(.tint)
                }
                Text(
                  [
                    tr("promptTime") + " " + seconds(result.promptDuration),
                    tr("generation") + " " + seconds(result.generationDuration),
                    tr("totalTime") + " " + seconds(result.totalDuration),
                  ].joined(separator: " · ")
                )
                .foregroundStyle(.secondary)
              }.monospacedDigit()
            }
          }
          ForEach(runtime.events.reversed()) { event in
            Text(
              event.date.formatted(date: .omitted, time: .standard) + " · " + event.name + " · "
                + tr(event.loaded ? "loaded" : "unloaded"))
          }
        }
        Text(tr("inferenceHelp")).font(.callout).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .confirmationDialog(
      tr(operation.rawValue),
      isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } }),
      titleVisibility: .visible, presenting: selection
    ) { model in
      Button(tr(operation.rawValue), role: operation == .unload ? .destructive : nil) {
        runtime.perform(operation, model: model)
      }
      Button(tr("cancel"), role: .cancel) {}
    } message: { model in
      Text(model.name + " · " + tr(operation == .unload ? "unloadHelp" : "testHelp"))
    }
  }

  private var unavailableRuntime: some View {
    let offline = runtime.failure == .offline
    let missing = offline && installation == .unknown
    let guidance: String
    if !offline {
      guidance = "runtimeHelp"
    } else if missing {
      guidance = "installHelp"
    } else {
      guidance = installation == .app ? "startupHelp" : "cliHelp"
    }
    return ContentUnavailableView {
      Label(tr(missing ? "notDetected" : "noRuntime"), systemImage: "network.slash")
    } description: {
      Text(tr(guidance))
    } actions: {
      if missing {
        Link(tr("getOllama"), destination: URL(string: "https://ollama.com/download/mac")!)
      }
    }
    .frame(maxWidth: .infinity)
    .onChange(of: runtime.refreshing, initial: true) {
      if !runtime.refreshing { installation = .detect() }
    }
  }

  @ViewBuilder private func section(_ title: String, models: [OllamaModel]?, isLoaded: Bool)
    -> some View
  {
    HStack {
      Text(tr(title) + " · " + (models?.count.formatted() ?? "—")).font(.title3.bold())
      Spacer()
      if !isLoaded, let date = runtime.inventoryDate {
        Text(date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(
          .secondary)
      }
    }
    if let models {
      if models.isEmpty {
        Text(tr(isLoaded ? "noneLoaded" : "noneInstalled")).foregroundStyle(.secondary)
      }
      ForEach(models) { model in
        modelRow(model, isLoaded: isLoaded)
      }
    } else {
      Text(tr("unavailable")).foregroundStyle(.secondary)
    }
  }

  private func modelRow(_ model: OllamaModel, isLoaded: Bool) -> some View {
    let info = runtime.info[model.name]
    let details = info?.details
    let architecture: String? = info?.architecture ?? details?.family ?? model.details?.family
    let parameters: String? = details?.parameterSize ?? model.details?.parameterSize
    let quantization: String? = details?.quantizationLevel ?? model.details?.quantizationLevel
    let description = [architecture, parameters, quantization].compactMap { $0 }.joined(
      separator: " · ")
    return VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(model.name).bold().textSelection(.enabled)
        Spacer()
        if model.remote || info?.remote == true {
          Text(tr("remoteModel"))
        } else {
          Button(tr("inspect")) { runtime.perform(.inspect, model: model) }
          if isLoaded {
            Button(tr("test")) {
              operation = .test
              selection = model
            }
            Button(tr("unload")) {
              operation = .unload
              selection = model
            }
          }
        }
      }.disabled(runtime.stopped || runtime.busy != nil)
      HStack {
        Text(tr(isLoaded ? "reportedMemory" : "disk") + " " + bytes(model.size))
        if isLoaded { Text("VRAM " + bytes(model.vram)) }
        Spacer()
        if isLoaded { Text(tr("context") + " " + (model.context?.formatted() ?? "—")) }
      }.monospacedDigit()
      Text(description).foregroundStyle(.secondary)
      if let info {
        Text(tr("maxContext") + " " + (info.context?.formatted() ?? "—"))
      }
      if isLoaded {
        Text(runtime.active?.name == model.name ? tr("testing") : tr("unknownActivity")).font(
          .caption
        ).foregroundStyle(.secondary)
      }
      Divider()
    }
  }
}
