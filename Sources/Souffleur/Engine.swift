import SwiftUI
import AppKit
import AVFoundation
import Combine
import UniformTypeIdentifiers

/// Écoute le micro et renvoie un niveau 0…1 (pour le défilement à la voix).
final class VoiceMonitor {
    private let engine = AVAudioEngine()
    private var running = false
    var onLevel: ((Float) -> Void)?
    var onError: ((String) -> Void)?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startEngine()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    ok ? self.startEngine() : self.onError?("Accès au micro refusé.")
                }
            }
        default:
            onError?("Accès au micro refusé. Autorisez Souffleur dans Réglages Système › Confidentialité › Micro.")
        }
    }

    private func startEngine() {
        guard !running else { return }
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0 else { onError?("Aucun micro détecté."); return }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(n))
            let db = 20 * log10(max(rms, 1e-7))
            let level = max(0, min(1, (db + 60) / 60))   // -60 dB → 0, 0 dB → 1
            DispatchQueue.main.async { self?.onLevel?(level) }
        }
        do {
            try engine.start()
            running = true
        } catch {
            input.removeTap(onBus: 0)
            onError?("Impossible de démarrer le micro : \(error.localizedDescription)")
        }
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }
}

/// Cœur de l'app : fenêtre du souffleur, défilement, actions.
final class Engine {
    static let shared = Engine()

    let settings = Settings.shared
    let state = ScrollState()
    let mic = MicState()

    private var panel: PrompterPanel!
    private var hostingView: PrompterHostingView!
    private var editorWindow: NSWindow?
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var lastSpeech: CFTimeInterval = 0
    private let voice = VoiceMonitor()
    private var bag = Set<AnyCancellable>()
    private var lastMode: PrompterMode?
    private var toastItem: DispatchWorkItem?
    private var globalScrollMonitor: Any?
    private var chapterScrollAccum: CGFloat = 0
    private var lastChapterJump: CFTimeInterval = 0

    var maxOffset: CGFloat { max(0, state.contentHeight - CGFloat(settings.fontSize) * 1.6) }

    func start() {
        panel = PrompterPanel()
        hostingView = PrompterHostingView(rootView: AnyView(PrompterView(settings: settings, state: state, engine: self)))
        hostingView.sizingOptions = []
        hostingView.engine = self
        panel.contentView = hostingView
        layoutPanel()
        panel.orderFrontRegardless()

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        settings.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.layoutPanel() } }
            .store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.layoutPanel() }

        // Maj + molette n'importe où (hors fenêtres de l'app, gérées localement)
        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.settings.shiftScrollEverywhere, e.modifierFlags.contains(.shift) else { return }
            self.handleChapterScroll(e)
        }

        voice.onLevel = { [weak self] l in self?.handleLevel(l) }
        voice.onError = { [weak self] msg in self?.mic.error = msg }
        settings.$voiceControl
            .removeDuplicates()
            .sink { [weak self] on in
                guard let self else { return }
                if on { self.mic.error = nil; self.voice.start() } else { self.voice.stop(); self.mic.level = 0 }
            }
            .store(in: &bag)
    }

    // MARK: Placement

    func availableScreens() -> [String] { NSScreen.screens.map(\.localizedName) }

    private func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if !settings.screenName.isEmpty, let s = screens.first(where: { $0.localizedName == settings.screenName }) {
            return s
        }
        return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first
    }

    func layoutPanel() {
        guard let panel, let screen = targetScreen() else { return }
        let w = CGFloat(settings.width), h = CGFloat(settings.height)
        let frame: NSRect
        switch settings.mode {
        case .notch:
            let inset = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : 6
            if state.topInset != inset { state.topInset = inset }
            frame = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h - inset,
                           width: w, height: h + inset)
        case .floating:
            if state.topInset != 0 { state.topInset = 0 }
            var tl: CGPoint
            if lastMode == .floating {
                tl = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
            } else if let saved = settings.floatingTopLeft,
                      NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(saved) }) {
                tl = saved
            } else {
                tl = CGPoint(x: screen.visibleFrame.midX - w / 2, y: screen.visibleFrame.maxY - 60)
            }
            frame = NSRect(x: tl.x, y: tl.y - h, width: w, height: h)
        }
        lastMode = settings.mode
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func panelWasMovedOrResized() {
        guard settings.mode == .floating else { return }
        let f = panel.frame
        settings.floatingTopLeft = CGPoint(x: f.minX, y: f.maxY)
        if abs(settings.width - f.width) > 0.5 { settings.width = f.width.rounded() }
        if abs(settings.height - f.height) > 0.5 { settings.height = f.height.rounded() }
    }

    // MARK: Défilement

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.1)
        lastTick = now

        if state.isSpeaking && now - lastSpeech > 0.7 { state.isSpeaking = false }

        guard state.isPlaying else { return }
        if settings.hoverPause && state.isHovering { return }
        if settings.voiceControl && !state.isSpeaking { return }

        let maxO = maxOffset
        if state.offset >= maxO {
            state.isPlaying = false
            showToast("Fin du texte")
            return
        }
        state.offset = min(maxO, state.offset + CGFloat(settings.speed * dt))
    }

    private func handleLevel(_ l: Float) {
        mic.level = mic.level * 0.5 + l * 0.5
        if Double(l) >= settings.voiceThreshold {
            lastSpeech = CACurrentMediaTime()
            if !state.isSpeaking { state.isSpeaking = true }
        }
    }

    // MARK: Actions

    func togglePlay() {
        if !state.isPlaying && state.offset >= maxOffset - 1 { state.offset = 0 }
        state.isPlaying.toggle()
        showToast(state.isPlaying ? (settings.voiceControl ? "Lecture (à la voix)" : "Lecture") : "Pause")
    }

    func rewind() {
        state.isPlaying = false
        withAnimation(.easeInOut(duration: 0.4)) { state.offset = 0 }
        showToast("Retour au début")
    }

    func changeSpeed(by d: Double) {
        settings.speed = min(300, max(5, settings.speed + d))
        showToast("Vitesse \(Int(settings.speed))")
    }

    func scrollBy(_ d: CGFloat) {
        state.offset = min(maxOffset, max(0, state.offset + d))
    }

    private func sortedCueOffsets() -> [CGFloat] {
        settings.cues.compactMap { state.cueOffsets[$0.id] }.sorted()
    }

    func nextCue() {
        if let y = sortedCueOffsets().first(where: { $0 > state.offset + 2 }) { jump(to: y) }
        else { showToast("Dernier repère") }
    }

    func previousCue() {
        jump(to: sortedCueOffsets().last(where: { $0 < state.offset - 2 }) ?? 0)
    }

    /// Maj + molette : un cran = un chapitre (vers le bas = suivant).
    func handleChapterScroll(_ e: NSEvent) {
        if e.momentumPhase != [] { return }           // ignore l'inertie du trackpad
        // Avec Maj, macOS transforme la molette verticale en horizontale.
        let d = e.scrollingDeltaY != 0 ? e.scrollingDeltaY : e.scrollingDeltaX
        guard d != 0 else { return }
        let now = CACurrentMediaTime()
        if now - lastChapterJump > 0.6 { chapterScrollAccum = 0 }
        chapterScrollAccum += d
        let threshold: CGFloat = e.hasPreciseScrollingDeltas ? 30 : 0.5
        guard abs(chapterScrollAccum) >= threshold, now - lastChapterJump > 0.3 else { return }
        lastChapterJump = now
        let forward = chapterScrollAccum < 0
        chapterScrollAccum = 0
        if forward { nextCue() } else { previousCue() }
        if let cue = currentCueTitle() { showToast(cue) }
    }

    private func currentCueTitle() -> String? {
        // repère dont la position est la plus proche de la cible actuelle
        let pairs = settings.cues.compactMap { c in state.cueOffsets[c.id].map { (c.title, $0) } }
        return pairs.min(by: { abs($0.1 - pendingJumpTarget) < abs($1.1 - pendingJumpTarget) })?.0
    }

    private var pendingJumpTarget: CGFloat = 0

    func jump(toCue id: Int) {
        if let y = state.cueOffsets[id] { jump(to: y) }
    }

    private func jump(to y: CGFloat) {
        pendingJumpTarget = y
        withAnimation(.easeInOut(duration: 0.35)) { state.offset = min(maxOffset, max(0, y)) }
    }

    func toggleVoice() {
        settings.voiceControl.toggle()
        showToast(settings.voiceControl ? "Contrôle vocal activé" : "Contrôle vocal désactivé")
    }

    func toggleVisible() {
        if panel.isVisible { panel.orderOut(nil) } else { layoutPanel(); panel.orderFrontRegardless() }
        state.isVisible = panel.isVisible
    }

    func showToast(_ text: String) {
        toastItem?.cancel()
        state.toast = text
        let item = DispatchWorkItem { [weak self] in self?.state.toast = nil }
        toastItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: item)
    }

    // MARK: Éditeur

    func showEditor() {
        if editorWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Souffleur"
            w.isReleasedWhenClosed = false
            w.sharingType = hiddenFromCapture ? .none : .readOnly   // l'éditeur reste lui aussi invisible en partage d'écran
            w.contentView = NSHostingView(rootView: EditorView(engine: self, settings: settings, state: state, mic: mic))
            w.center()
            w.setFrameAutosaveName("SouffleurEditor")
            editorWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        editorWindow?.makeKeyAndOrderFront(nil)
    }

    func importScript() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.plainText, .text, UTType(filenameExtension: "md") ?? .plainText]
        p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url else { return }
        if let s = try? String(contentsOf: url, encoding: .utf8) {
            settings.script = s
            rewind()
        }
    }

    func exportScript() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "texte-souffleur.md"
        guard p.runModal() == .OK, let url = p.url else { return }
        try? settings.script.write(to: url, atomically: true, encoding: .utf8)
    }
}
