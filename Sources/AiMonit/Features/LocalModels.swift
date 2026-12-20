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
  var label: String {
    switch self {
    case .paused: tr("paused")
    case .connecting: tr("connecting")
    case .partial: tr("partialShort")
    case .online: tr("online")
    case .failed(let reason): tr(reason.rawValue)
    }
  }
}

struct LocalModels: View {
  let monitor: Monitor
  var runtime: LocalRuntime { monitor.runtime }
  @State private var connectedBefore = false
  @State private var installation = OllamaInstallation.unknown
  @State private var selection: OllamaModel?
  @State private var operation = ModelAction.inspect
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Image(systemName: "shippingbox").font(.title2).foregroundStyle(Design.mint).frame(
            width: 40, height: 40
          ).background(Design.teal, in: .rect(cornerRadius: 8))
          VStack(alignment: .leading) {
            Text("Ollama" + (runtime.version.map { " · " + $0 } ?? "")).font(.headline)
            HStack {
              Text(runtime.status.label).foregroundStyle(
                runtime.status == .online ? Design.mint : Design.secondary)
              if let date = runtime.updated {
                Text(date.formatted(date: .omitted, time: .standard))
              }
            }.foregroundStyle(Design.secondary)
          }
          Spacer()
          if runtime.refreshing { ProgressView().controlSize(.small) }
          Button(tr("refreshNow")) { runtime.refresh() }.disabled(
            runtime.stopped || runtime.refreshing || runtime.busy != nil)
        }.padding(16).surface().buttonStyle(ActionStyle())
        if runtime.loaded == nil && runtime.installed == nil {
          if runtime.failure != nil {
            unavailableRuntime
          } else {
            StateMessage(symbol: "shippingbox", title: runtime.status.label)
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
          Label(tr("runtimeMemoryHelp"), systemImage: "info.circle").font(Design.detail)
            .foregroundStyle(Design.muted)
        }
        if !runtime.sessions.isEmpty || !runtime.events.isEmpty || runtime.active != nil {
          Divider()
          if let sample = monitor.sample {
            Text(tr("activity")).font(Design.section)
            Activity(
              runtime: runtime, pressure: monitor.pressure, history: monitor.history, sample: sample
            ).padding(16).surface()
            Text(tr("timelineHelp")).font(.caption).foregroundStyle(Design.secondary)
          }
          Text(tr("observations")).font(Design.section)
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
                .foregroundStyle(Design.secondary)
              }.monospacedDigit().padding(16).surface()
            }
          }
          ForEach(runtime.events.reversed()) { event in
            Text(
              event.date.formatted(date: .omitted, time: .standard) + " · " + event.name + " · "
                + tr(event.loaded ? "loaded" : "unloaded"))
          }
        } else {
          Text(tr("observations")).font(Design.section)
          StateMessage(symbol: "clock", title: tr("historyEmpty"), detail: tr("noObservations"))
        }
        Text(tr("inferenceHelp")).font(.callout).foregroundStyle(Design.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .onChange(of: runtime.status, initial: true) {
      if runtime.status == .online { connectedBefore = true }
      if runtime.failure != nil { installation = .detect() }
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
    let running = monitor.sample?.groups.contains { $0.id.name == "Ollama" } == true
    let missing =
      !running && !connectedBefore && runtime.failure == .offline && installation == .unknown
    let stopped = !running && runtime.failure == .offline && installation != .unknown
    let heading: String
    let guidance: String
    if missing {
      heading = "notDetected"
      guidance = "installHelp"
    } else if stopped {
      heading = "serverStopped"
      guidance = installation == .app ? "startupHelp" : "cliHelp"
    } else {
      heading = "serverLost"
      guidance = runtime.failure == .offline ? "serverHelp" : "runtimeHelp"
    }
    return VStack(spacing: 12) {
      Image(systemName: missing ? "shippingbox" : "powerplug").font(.title).foregroundStyle(
        missing || stopped ? Design.muted : Design.warning)
      Text(tr(heading)).font(.headline)
      Text(tr(guidance)).multilineTextAlignment(.center).foregroundStyle(Design.secondary).frame(
        maxWidth: 380)
      if missing, let url = URL(string: "https://ollama.com/download/mac") {
        Link(tr("getOllama"), destination: url)
      }
    }.padding(28).frame(maxWidth: .infinity).surface()
  }

  @ViewBuilder private func section(_ title: String, models: [OllamaModel]?, isLoaded: Bool)
    -> some View
  {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(tr(title)).font(Design.section)
        Text(models?.count.formatted() ?? "—").foregroundStyle(Design.secondary).monospacedDigit()
        Spacer()
        if !isLoaded, let date = runtime.inventoryDate {
          Text(date.formatted(date: .omitted, time: .standard)).font(Design.detail).foregroundStyle(
            Design.muted)
        }
      }
      if let models, !models.isEmpty {
        VStack(spacing: 0) {
          ForEach(models) { model in
            if model.name != models.first?.name { Design.line.frame(height: 1) }
            modelRow(model, isLoaded: isLoaded)
          }
        }.surface()
      } else if models != nil {
        StateMessage(
          symbol: "shippingbox", title: tr(isLoaded ? "noneLoaded" : "noneInstalled"),
          detail: isLoaded ? tr("noModelsHelp") : nil)
      } else {
        StateMessage(symbol: "minus.circle", title: tr("unavailable"))
      }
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
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "shippingbox").foregroundStyle(Design.mint)
        VStack(alignment: .leading, spacing: 3) {
          Text(model.name).font(.headline).textSelection(.enabled)
          Text(description.isEmpty ? tr("unavailable") : description).font(Design.detail)
            .foregroundStyle(Design.secondary)
        }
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
      }.buttonStyle(ActionStyle()).disabled(runtime.stopped || runtime.busy != nil)
      Design.line.frame(height: 1)
      HStack(alignment: .top, spacing: 18) {
        field(isLoaded ? "reportedMemory" : "disk", bytes(model.size))
        if isLoaded {
          field("VRAM", bytes(model.vram))
          field("context", model.context?.formatted() ?? "—")
        }
        if let info { field("maxContext", info.context?.formatted() ?? "—") }
        Spacer(minLength: 0)
      }
      if isLoaded {
        if runtime.active?.name == model.name {
          Text(tr("testing")).foregroundStyle(Design.mint)
        } else if let last = runtime.sessions.last(where: { $0.name == model.name }) {
          Text(
            tr("lastTest") + " · " + last.start.formatted(date: .omitted, time: .standard) + " · "
              + speed(last.result)
          ).font(Design.detail).foregroundStyle(Design.secondary)
        } else {
          Text(tr("notObserved")).font(Design.detail).foregroundStyle(Design.muted)
        }
      }
    }.padding(16)
  }

  private func field(_ key: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(tr(key)).font(Design.caption).foregroundStyle(Design.muted)
      Text(value).monospacedDigit().fontWeight(.medium)
    }
  }
}
