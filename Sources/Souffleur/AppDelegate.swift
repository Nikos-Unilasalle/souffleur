import AppKit
import Carbon

/// Raccourcis clavier globaux (sans permission d'accessibilité).
final class HotKeys {
    private var refs: [EventHotKeyRef?] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    func register(_ keyCode: Int, modifiers: Int = controlKey | optionKey, _ action: @escaping () -> Void) {
        installHandlerIfNeeded()
        let id = UInt32(actions.count + 1)
        actions[id] = action
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x53_4F_55_46), id: id) // 'SOUF'
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let me = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.actions[hk.id]?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = [], _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        keyEquivalentModifierMask = mods
        target = self
    }
    required init(coder: NSCoder) { fatalError("non supporté") }
    @objc private func fire() { handler() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let hotKeys = HotKeys()
    private var engine: Engine { Engine.shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        engine.start()
        buildStatusItem()
        registerHotKeys()
        engine.showEditor()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        engine.showEditor()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        engine.settings.saveScriptNow()
    }

    private func registerHotKeys() {
        hotKeys.register(kVK_Space) { [weak self] in self?.engine.togglePlay() }
        hotKeys.register(kVK_UpArrow) { [weak self] in self?.engine.changeSpeed(by: 10) }
        hotKeys.register(kVK_DownArrow) { [weak self] in self?.engine.changeSpeed(by: -10) }
        hotKeys.register(kVK_RightArrow) { [weak self] in self?.engine.nextCue() }
        hotKeys.register(kVK_LeftArrow) { [weak self] in self?.engine.previousCue() }
        hotKeys.register(kVK_ANSI_R) { [weak self] in self?.engine.rewind() }
        hotKeys.register(kVK_ANSI_V) { [weak self] in self?.engine.toggleVoice() }
        hotKeys.register(kVK_ANSI_H) { [weak self] in self?.engine.toggleVisible() }
        hotKeys.register(kVK_ANSI_E) { [weak self] in self?.engine.showEditor() }
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Souffleur")
        let m = NSMenu()
        let co: NSEvent.ModifierFlags = [.control, .option]
        func arrow(_ k: Int) -> String { String(Character(UnicodeScalar(k)!)) }
        m.addItem(ClosureMenuItem("Lecture / Pause", key: " ", mods: co) { [weak self] in self?.engine.togglePlay() })
        m.addItem(ClosureMenuItem("Retour au début", key: "r", mods: co) { [weak self] in self?.engine.rewind() })
        m.addItem(ClosureMenuItem("Repère suivant", key: arrow(NSRightArrowFunctionKey), mods: co) { [weak self] in self?.engine.nextCue() })
        m.addItem(ClosureMenuItem("Repère précédent", key: arrow(NSLeftArrowFunctionKey), mods: co) { [weak self] in self?.engine.previousCue() })
        m.addItem(.separator())
        m.addItem(ClosureMenuItem("Contrôle vocal on/off", key: "v", mods: co) { [weak self] in self?.engine.toggleVoice() })
        m.addItem(ClosureMenuItem("Afficher / masquer le souffleur", key: "h", mods: co) { [weak self] in self?.engine.toggleVisible() })
        m.addItem(ClosureMenuItem("Texte et réglages…", key: "e", mods: co) { [weak self] in self?.engine.showEditor() })
        m.addItem(.separator())
        m.addItem(ClosureMenuItem("Quitter Souffleur", key: "q", mods: .command) { NSApp.terminate(nil) })
        statusItem.menu = m
    }

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Masquer Souffleur", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quitter Souffleur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Édition")
        edit.addItem(withTitle: "Annuler", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Rétablir", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Couper", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Rechercher…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
            .tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        editItem.submenu = edit
        main.addItem(editItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Fenêtre")
        win.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Réduire", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        main.addItem(winItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = win
    }
}
