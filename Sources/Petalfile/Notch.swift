import SwiftUI
import AppKit
import PetalCore

private let gold = Color(red: 0.93, green: 0.74, blue: 0.29)

struct NotchNote: View {
    let title: String
    let detail: String
    let undoTitle: String
    var onUndo: (() -> Void)?
    var onLook: () -> Void
    @State private var glow = false
    @State private var looked = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.fill").foregroundStyle(gold).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(.white)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2) }
            }
            Spacer(minLength: 8)
            if let onUndo { Button(undoTitle, action: onUndo).buttonStyle(.bordered).tint(gold).controlSize(.small) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(width: 380)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(gold.opacity(looked ? 0.12 : 0.85), lineWidth: 1.5))
        .shadow(color: gold.opacity(looked ? 0 : (glow ? 0.85 : 0.25)), radius: glow && !looked ? 18 : 6)
        .padding(28)
        .animation(.easeOut(duration: 0.5), value: looked)
        .onHover { inside in
            if inside && !looked { looked = true; onLook() }
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { glow = true } }
        .accessibilityElement(children: .contain)
    }
}

@MainActor
final class NotchPanel {
    static let shared = NotchPanel()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    func show(title: String, detail: String, undoTitle: String, onUndo: (() -> Void)?, hideFromCapture: Bool = true) {
        dismiss(animated: false)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let view = NotchNote(title: title, detail: detail, undoTitle: undoTitle, onUndo: onUndo.map { action in { [weak self] in action(); self?.dismiss(animated: true) } },
                             onLook: { [weak self] in self?.scheduleDismiss(after: 3) })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.sharingType = hideFromCapture ? .none : .readOnly
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityLabel(title)

        let x = screen.frame.midX - size.width / 2
        let finalY = screen.visibleFrame.maxY - size.height + 20
        panel.setFrame(NSRect(x: x, y: finalY + size.height, width: size.width, height: size.height), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(NSRect(x: x, y: finalY, width: size.width, height: size.height), display: true)
            panel.animator().alphaValue = 1
        }
        self.panel = panel
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: "\(title). \(detail)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        scheduleDismiss(after: 30)
    }

    func scheduleDismiss(after seconds: TimeInterval) {
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.dismiss(animated: true) }
        }
    }

    func dismiss(animated: Bool) {
        dismissTimer?.invalidate()
        guard let panel else { return }
        self.panel = nil
        guard animated else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            panel.animator().alphaValue = 0
            var frame = panel.frame
            frame.origin.y += frame.height * 0.5
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: { panel.orderOut(nil) })
    }
}

@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()
    private var sound: NSSound?

    func play() {
        sound = NSSound(data: Chime.wav())
        sound?.volume = 0.5
        sound?.play()
    }
}
