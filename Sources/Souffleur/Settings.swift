import SwiftUI
import AppKit

enum PrompterMode: String, CaseIterable, Identifiable {
    case notch, floating
    var id: String { rawValue }
    var label: String { self == .notch ? "Sous la caméra" : "Fenêtre flottante" }
}

struct ScriptBlock: Identifiable, Equatable {
    let id: Int
    let text: String
    let isCue: Bool
}

struct Cue: Identifiable, Equatable {
    let id: Int
    let title: String
}

/// Réglages persistants (UserDefaults) + texte du script (fichier).
final class Settings: ObservableObject {
    static let shared = Settings()
    private let ud = UserDefaults.standard

    @Published var script: String { didSet { blocks = Settings.parse(script); saveScriptSoon() } }
    @Published private(set) var blocks: [ScriptBlock]

    @Published var mode: PrompterMode { didSet { ud.set(mode.rawValue, forKey: "mode") } }
    @Published var screenName: String { didSet { ud.set(screenName, forKey: "screenName") } }
    @Published var width: Double { didSet { ud.set(width, forKey: "width") } }
    @Published var height: Double { didSet { ud.set(height, forKey: "height") } }
    @Published var fontSize: Double { didSet { ud.set(fontSize, forKey: "fontSize") } }
    @Published var lineSpacing: Double { didSet { ud.set(lineSpacing, forKey: "lineSpacing") } }
    @Published var textColorHex: String { didSet { ud.set(textColorHex, forKey: "textColorHex") } }
    @Published var backgroundOpacity: Double { didSet { ud.set(backgroundOpacity, forKey: "backgroundOpacity") } }
    @Published var mirror: Bool { didSet { ud.set(mirror, forKey: "mirror") } }
    @Published var speed: Double { didSet { ud.set(speed, forKey: "speed") } }
    @Published var hoverPause: Bool { didSet { ud.set(hoverPause, forKey: "hoverPause") } }
    @Published var voiceControl: Bool { didSet { ud.set(voiceControl, forKey: "voiceControl") } }
    @Published var voiceThreshold: Double { didSet { ud.set(voiceThreshold, forKey: "voiceThreshold") } }
    @Published var shiftScrollEverywhere: Bool { didSet { ud.set(shiftScrollEverywhere, forKey: "shiftScrollEverywhere") } }

    var floatingTopLeft: CGPoint? {
        get {
            guard ud.object(forKey: "floatX") != nil else { return nil }
            return CGPoint(x: ud.double(forKey: "floatX"), y: ud.double(forKey: "floatY"))
        }
        set {
            if let p = newValue { ud.set(p.x, forKey: "floatX"); ud.set(p.y, forKey: "floatY") }
            else { ud.removeObject(forKey: "floatX"); ud.removeObject(forKey: "floatY") }
        }
    }

    var cues: [Cue] { blocks.filter(\.isCue).map { Cue(id: $0.id, title: $0.text) } }

    private init() {
        let ud = UserDefaults.standard
        func dbl(_ k: String, _ def: Double) -> Double { ud.object(forKey: k) == nil ? def : ud.double(forKey: k) }
        func bool(_ k: String, _ def: Bool) -> Bool { ud.object(forKey: k) == nil ? def : ud.bool(forKey: k) }

        let s = (try? String(contentsOf: Settings.scriptURL, encoding: .utf8)) ?? Settings.defaultScript
        script = s
        blocks = Settings.parse(s)
        mode = PrompterMode(rawValue: ud.string(forKey: "mode") ?? "") ?? .notch
        screenName = ud.string(forKey: "screenName") ?? ""
        width = dbl("width", 560)
        height = dbl("height", 170)
        fontSize = dbl("fontSize", 26)
        lineSpacing = dbl("lineSpacing", 4)
        textColorHex = ud.string(forKey: "textColorHex") ?? "#FFFFFF"
        backgroundOpacity = dbl("backgroundOpacity", 1.0)
        mirror = bool("mirror", false)
        speed = dbl("speed", 40)
        hoverPause = bool("hoverPause", true)
        voiceControl = bool("voiceControl", false)
        voiceThreshold = dbl("voiceThreshold", 0.35)
        shiftScrollEverywhere = bool("shiftScrollEverywhere", true)
    }

    // MARK: Script

    static func parse(_ s: String) -> [ScriptBlock] {
        s.components(separatedBy: "\n").enumerated().map { i, raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let t = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                return ScriptBlock(id: i, text: t.isEmpty ? "Repère" : t, isCue: true)
            }
            return ScriptBlock(id: i, text: raw, isCue: false)
        }
    }

    static var scriptURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Souffleur", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("script.md")
    }

    private var saveItem: DispatchWorkItem?
    private func saveScriptSoon() {
        saveItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveScriptNow() }
        saveItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    func saveScriptNow() {
        try? script.write(to: Settings.scriptURL, atomically: true, encoding: .utf8)
    }

    static let defaultScript = """
    # Introduction
    Bonjour à toutes et à tous, et merci d'être là.
    Ce texte défile juste sous la caméra : vous lisez en gardant le regard vers vos interlocuteurs.

    # Comment ça marche
    Cliquez sur le souffleur pour lancer ou mettre en pause.
    Survolez-le avec la souris pour une pause instantanée.
    Faites défiler avec le trackpad pour revenir en arrière.

    # Repères
    Chaque ligne qui commence par # devient un repère.
    Passez au repère suivant avec Contrôle + Option + flèche droite,
    et revenez au précédent avec Contrôle + Option + flèche gauche.

    # Conclusion
    Merci pour votre attention !
    """
}

/// État de défilement (change très souvent → objet séparé).
final class ScrollState: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var isPlaying = false
    @Published var isHovering = false
    @Published var isSpeaking = false
    @Published var toast: String?
    @Published var contentHeight: CGFloat = 1
    @Published var cueOffsets: [Int: CGFloat] = [:]
    @Published var topInset: CGFloat = 0
    @Published var isVisible = true
}

final class MicState: ObservableObject {
    @Published var level: Float = 0
    @Published var error: String?
}

/// SOUFFLEUR_VISIBLE_IN_CAPTURE=1 → fenêtres visibles en capture (tests uniquement).
let hiddenFromCapture = ProcessInfo.processInfo.environment["SOUFFLEUR_VISIBLE_IN_CAPTURE"] == nil

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X",
                      Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)),
                      Int(round(c.blueComponent * 255)))
    }
}
