import SwiftUI
import AppKit

// MARK: - Fenêtre

/// Panneau sans bordure, toujours au premier plan, sur tous les Bureaux,
/// au-dessus des apps plein écran et exclu des captures / partages d'écran.
final class PrompterPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 150),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        sharingType = hiddenFromCapture ? .none : .readOnly   // invisible en partage d'écran et captures
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Autorise le placement dans la zone de la barre des menus / encoche.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Vue hôte : gère souris (clic = lecture/pause, glisser = déplacer/redimensionner),
/// survol (pause) et molette/trackpad (défilement manuel).
final class PrompterHostingView: NSHostingView<AnyView> {
    weak var engine: Engine?
    private var trackingArea: NSTrackingArea?
    private var downPoint: NSPoint = .zero
    private var startFrame: NSRect = .zero
    private var didDrag = false
    private enum DragKind { case none, move, resize }
    private var dragKind: DragKind = .none

    required init(rootView: AnyView) { super.init(rootView: rootView) }
    required init?(coder: NSCoder) { fatalError("init(coder:) non supporté") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        trackingArea = t
    }

    override func mouseEntered(with event: NSEvent) { engine?.state.isHovering = true }
    override func mouseExited(with event: NSEvent) { engine?.state.isHovering = false }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) { engine?.handleChapterScroll(event); return }
        let k: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        engine?.scrollBy(-event.scrollingDeltaY * k)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        startFrame = window?.frame ?? .zero
        didDrag = false
        if engine?.settings.mode == .floating {
            let loc = event.locationInWindow
            dragKind = (loc.x > bounds.width - 28 && loc.y < 28) ? .resize : .move
        } else {
            dragKind = .none
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downPoint.x, dy = p.y - downPoint.y
        if abs(dx) + abs(dy) > 3 { didDrag = true }
        guard didDrag, let w = window else { return }
        switch dragKind {
        case .move:
            w.setFrameOrigin(NSPoint(x: startFrame.minX + dx, y: startFrame.minY + dy))
        case .resize:
            let nw = max(220, startFrame.width + dx)
            let nh = max(80, startFrame.height - dy)
            w.setFrame(NSRect(x: startFrame.minX, y: startFrame.maxY - nh, width: nw, height: nh), display: true)
        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            if dragKind != .none { engine?.panelWasMovedOrResized() }
        } else {
            engine?.togglePlay()
        }
        didDrag = false
    }
}

// MARK: - Vues SwiftUI

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct CueOffsetsKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

struct ScriptTextView: View, Equatable {
    let blocks: [ScriptBlock]
    let fontSize: Double
    let lineSpacing: Double
    let colorHex: String

    var body: some View {
        let color = Color(hex: colorHex)
        VStack(alignment: .leading, spacing: fontSize * 0.22) {
            ForEach(blocks) { b in
                if b.isCue {
                    Text("▸ " + b.text.uppercased())
                        .font(.system(size: max(11, fontSize * 0.48), weight: .heavy))
                        .kerning(1)
                        .foregroundStyle(Color.orange)
                        .padding(.top, fontSize * 0.35)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: CueOffsetsKey.self,
                                                   value: [b.id: g.frame(in: .named("script")).minY])
                        })
                } else {
                    Text(b.text.isEmpty ? " " : b.text)
                        .font(.system(size: fontSize, weight: .semibold))
                        .lineSpacing(lineSpacing)
                        .foregroundStyle(color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Color.clear.frame(height: 400) // marge de fin
        }
        .coordinateSpace(name: "script")
        .background(GeometryReader { g in
            Color.clear.preference(key: ContentHeightKey.self, value: g.size.height - 400)
        })
    }
}

struct PrompterView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var state: ScrollState
    let engine: Engine

    var body: some View {
        let notch = settings.mode == .notch
        let r: CGFloat = notch ? 22 : 16
        let shape = UnevenRoundedRectangle(topLeadingRadius: notch ? 0 : r,
                                           bottomLeadingRadius: r,
                                           bottomTrailingRadius: r,
                                           topTrailingRadius: notch ? 0 : r,
                                           style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(Color.black.opacity(settings.backgroundOpacity))

            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    ScriptTextView(blocks: settings.blocks,
                                   fontSize: settings.fontSize,
                                   lineSpacing: settings.lineSpacing,
                                   colorHex: settings.textColorHex)
                        .equatable()
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 22)
                        .padding(.top, 4)
                        .offset(y: -state.offset)
                }
                .scaleEffect(x: settings.mirror ? -1 : 1, y: 1)
                .clipped()
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.04),
                        .init(color: .black, location: 0.72),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                )
                .padding(.top, state.topInset)
                .onPreferenceChange(ContentHeightKey.self) { h in
                    if abs(state.contentHeight - h) > 0.5 { state.contentHeight = max(1, h) }
                }
                .onPreferenceChange(CueOffsetsKey.self) { v in
                    if state.cueOffsets != v { state.cueOffsets = v }
                }

            overlays(notch: notch)
        }
        .clipShape(shape)
    }

    @ViewBuilder
    private func overlays(notch: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if let t = state.toast {
                Text(t)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.18)))
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 6)
                    .transition(.opacity)
            }
            HStack(spacing: 8) {
                statusIcons
                Spacer()
                if !notch {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.horizontal, notch ? 22 : 10)
            .padding(.bottom, 7)
            // Barre de progression
            GeometryReader { g in
                let p = engine.maxOffset > 0 ? min(1, state.offset / engine.maxOffset) : 0
                Rectangle().fill(Color.white.opacity(0.35))
                    .frame(width: g.size.width * p, height: 2)
            }
            .frame(height: 2)
        }
        .animation(.easeOut(duration: 0.2), value: state.toast)
    }

    private var statusIcons: some View {
        HStack(spacing: 6) {
            if !state.isPlaying {
                Image(systemName: "pause.fill")
            } else if settings.hoverPause && state.isHovering {
                Image(systemName: "hand.raised.fill")
            }
            if settings.voiceControl {
                Image(systemName: state.isSpeaking ? "mic.fill" : "mic")
                    .foregroundStyle(state.isSpeaking ? Color.green : Color.white.opacity(0.45))
            }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.white.opacity(0.55))
    }
}
