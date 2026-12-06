import SwiftUI

struct EditorView: View {
    let engine: Engine
    @ObservedObject var settings: Settings
    let state: ScrollState
    let mic: MicState

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    PlayControls(engine: engine, state: state)
                    Spacer()
                    Button("Importer…") { engine.importScript() }
                    Button("Exporter…") { engine.exportScript() }
                }
                TextEditor(text: $settings.script)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
                Text("Astuce : une ligne qui commence par **#** devient un repère (ex. « # Partie 2 »). Le texte est enregistré automatiquement.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(minWidth: 440)

            SettingsPane(engine: engine, settings: settings, mic: mic)
                .frame(minWidth: 320, idealWidth: 350, maxWidth: 460)
        }
    }
}

struct PlayControls: View {
    let engine: Engine
    @ObservedObject var state: ScrollState

    var body: some View {
        HStack(spacing: 6) {
            Button { engine.rewind() } label: { Image(systemName: "backward.end.fill") }
                .help("Retour au début (⌃⌥R)")
            Button { engine.previousCue() } label: { Image(systemName: "chevron.left") }
                .help("Repère précédent (⌃⌥←)")
            Button { engine.togglePlay() } label: {
                Label(state.isPlaying ? "Pause" : "Lecture",
                      systemImage: state.isPlaying ? "pause.fill" : "play.fill")
                    .frame(minWidth: 70)
            }
            .help("Lecture / pause (⌃⌥Espace)")
            Button { engine.nextCue() } label: { Image(systemName: "chevron.right") }
                .help("Repère suivant (⌃⌥→)")
            Button { engine.toggleVisible() } label: {
                Image(systemName: state.isVisible ? "eye" : "eye.slash")
            }
            .help("Afficher / masquer le souffleur (⌃⌥H)")
        }
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var unit: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value))\(unit)").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

struct MicMeter: View {
    @ObservedObject var mic: MicState
    let threshold: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule()
                    .fill(Double(mic.level) >= threshold ? Color.green : Color.gray)
                    .frame(width: g.size.width * CGFloat(mic.level))
                Rectangle().fill(Color.red)
                    .frame(width: 2)
                    .offset(x: g.size.width * threshold - 1)
            }
        }
        .frame(height: 8)
    }
}

struct MicError: View {
    @ObservedObject var mic: MicState
    var body: some View {
        if let e = mic.error {
            Text(e).font(.caption).foregroundStyle(.red)
        }
    }
}

struct SettingsPane: View {
    let engine: Engine
    @ObservedObject var settings: Settings
    let mic: MicState

    var body: some View {
        Form {
            Section("Position") {
                Picker("Mode", selection: $settings.mode) {
                    ForEach(PrompterMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Écran", selection: $settings.screenName) {
                    Text("Automatique").tag("")
                    ForEach(engine.availableScreens(), id: \.self) { Text($0).tag($0) }
                }
                SliderRow(title: "Largeur", value: $settings.width, range: 220...1600, unit: " pt")
                SliderRow(title: "Hauteur", value: $settings.height, range: 60...900, unit: " pt")
                if settings.mode == .floating {
                    Text("Glissez la fenêtre pour la déplacer, et son coin inférieur droit pour la redimensionner.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Texte") {
                SliderRow(title: "Taille du texte", value: $settings.fontSize, range: 12...80)
                SliderRow(title: "Interligne", value: $settings.lineSpacing, range: 0...30)
                ColorPicker("Couleur du texte",
                            selection: Binding(get: { Color(hex: settings.textColorHex) },
                                               set: { settings.textColorHex = $0.hexString }),
                            supportsOpacity: false)
                HStack(spacing: 8) {
                    ForEach(["#FFFFFF", "#FFE066", "#7CFFB2", "#8FD3FF", "#FF9F7A"], id: \.self) { hex in
                        Circle().fill(Color(hex: hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(Color.secondary.opacity(0.5)))
                            .onTapGesture { settings.textColorHex = hex }
                    }
                }
                SliderRow(title: "Opacité du fond",
                          value: Binding(get: { settings.backgroundOpacity * 100 },
                                         set: { settings.backgroundOpacity = $0 / 100 }),
                          range: 30...100, unit: " %")
                Toggle("Miroir (prompteur à vitre)", isOn: $settings.mirror)
            }

            Section("Défilement") {
                SliderRow(title: "Vitesse", value: $settings.speed, range: 5...300)
                Toggle("Pause quand la souris survole le souffleur", isOn: $settings.hoverPause)
                Toggle("Maj + molette change de repère partout (pas seulement sur le souffleur)", isOn: $settings.shiftScrollEverywhere)
                Text("Clic sur le souffleur = lecture / pause. Trackpad ou molette = défilement manuel. Maj + molette = repère suivant / précédent.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Contrôle vocal") {
                Toggle("Défiler seulement quand je parle", isOn: $settings.voiceControl)
                if settings.voiceControl {
                    SliderRow(title: "Seuil de détection",
                              value: Binding(get: { settings.voiceThreshold * 100 },
                                             set: { settings.voiceThreshold = $0 / 100 }),
                              range: 5...90)
                    MicMeter(mic: mic, threshold: settings.voiceThreshold)
                    Text("Parlez normalement : la barre doit dépasser le trait rouge. Montez le seuil si le bruit ambiant fait défiler le texte.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                MicError(mic: mic)
            }

            Section("Repères") {
                let cues = settings.cues
                if cues.isEmpty {
                    Text("Aucun repère. Ajoutez des lignes « # Titre » dans le texte.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(cues) { cue in
                        Button { engine.jump(toCue: cue.id) } label: {
                            Label(cue.title, systemImage: "arrow.right.circle")
                        }
                        .buttonStyle(.link)
                    }
                }
            }

            Section("Raccourcis (fonctionnent partout)") {
                shortcut("⌃⌥ Espace", "Lecture / pause")
                shortcut("⌃⌥ ↑ / ↓", "Plus vite / moins vite")
                shortcut("⌃⌥ → / ←", "Repère suivant / précédent")
                shortcut("Maj + molette", "Repère suivant / précédent")
                shortcut("⌃⌥ R", "Retour au début")
                shortcut("⌃⌥ V", "Contrôle vocal on/off")
                shortcut("⌃⌥ H", "Afficher / masquer le souffleur")
                shortcut("⌃⌥ E", "Ouvrir cette fenêtre")
            }
        }
        .formStyle(.grouped)
    }

    private func shortcut(_ keys: String, _ what: String) -> some View {
        HStack {
            Text(keys).font(.system(.body, design: .monospaced))
            Spacer()
            Text(what).foregroundStyle(.secondary)
        }
    }
}
