import AppKit
import Observation
import SwiftUI

/// The alerts on screen, newest at the bottom.
@MainActor @Observable final class AlertDeck {
    struct Card: Identifiable {
        let id = UUID()
        var events: [AlertEvent]
        fileprivate(set) var remaining = AlertDeck.life

        init(events: [AlertEvent]) { self.events = events }
        var mood: CatMood { events.min { $0.kind.rawValue < $1.kind.rawValue }?.mood ?? .happy }
        var title: String { AlertEvent.summary(events).title }
        var text: String { AlertEvent.summary(events).text }
        /// Like a macOS notification, a long text gets a second line and a taller card.
        @MainActor var height: CGFloat {
            let wide = (text as NSString).size(withAttributes: [.font: AlertPanel.font]).width.rounded(.up) > AlertPanel.textWidth
            return AlertPanel.size.height + (wide ? AlertPanel.line : 0)
        }
    }

    nonisolated static let life = 8.0, most = 3, away = 60.0
    private(set) var cards: [Card] = []
    var hovered: UUID?

    /// Extra alerts are merged into the last card.
    func add(_ events: [AlertEvent]) {
        for event in events {
            if cards.count < Self.most { cards.append(Card(events: [event])) }
            else {
                cards[Self.most - 1].events.append(event)
                cards[Self.most - 1].remaining = Self.life
            }
        }
    }

    func remove(_ id: UUID) { cards.removeAll { $0.id == id } }

    /// Time counts only while someone is there to see it. Hovering stops it for all, so nothing moves under the pointer.
    func pass(_ seconds: Double, idle: Double) {
        guard hovered == nil, idle < Self.away, !cards.isEmpty else { return }
        for index in cards.indices { cards[index].remaining -= seconds }
        if cards.contains(where: { $0.remaining <= 0 }) { cards.removeAll { $0.remaining <= 0 } }
    }
}

/// Shows alerts in the top right corner without ever taking keyboard focus.
@MainActor final class AlertPanel {
    /// Measured from a macOS notification with one line of text
    static let size = NSSize(width: 344, height: 58)
    static let line: CGFloat = 16, gap: CGFloat = 8
    static let font = NSFont.systemFont(ofSize: 13)
    static let icon: CGFloat = 32, side: CGFloat = 13
    /// Room at the end of the text for the close button
    static let end: CGFloat = 28
    static let textWidth = size.width - side - icon - side - end
    /// Room around the cards for their shadow. The top and right are where macOS places its own notifications.
    static let inset = NSEdgeInsets(top: 11, left: 24, bottom: 32, right: 16)

    let deck = AlertDeck()
    private let prefs: Prefs
    private let screen: () -> NSScreen?
    private let open: ([AlertEvent]) -> Void
    private var panel: NSPanel?
    private var clock: Task<Void, Never>?

    init(prefs: Prefs, screen: @escaping () -> NSScreen?, open: @escaping ([AlertEvent]) -> Void) {
        self.prefs = prefs; self.screen = screen; self.open = open
    }

    func show(_ events: [AlertEvent]) {
        guard !events.isEmpty else { return }
        let panel = panel ?? make()
        self.panel = panel
        if !panel.isVisible, let area = (screen() ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width, y: area.maxY - panel.frame.height))
        }
        panel.orderFrontRegardless()
        withAnimation(.easeOut(duration: 0.25)) { deck.add(events) }
        let spoken = AlertEvent.summary(events)
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: spoken.title + ". " + spoken.text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
        if clock == nil { clock = Task { [weak self] in await self?.run() } }
    }

    private func run() async {
        var step = 0.1
        while !deck.cards.isEmpty {
            do { try await Task.sleep(for: .seconds(step)) } catch { return }
            // Hover events don't reliably reach a panel that is never key, so look where the pointer is.
            let over = panel.flatMap { Self.card(at: NSEvent.mouseLocation, in: $0.frame, deck.cards) }
            if deck.hovered != over { deck.hovered = over }
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            withAnimation(.easeIn(duration: 0.2)) { deck.pass(step, idle: idle) }
            step = idle < AlertDeck.away ? 0.1 : 1 // Nobody is there, so check less often
        }
        clock = nil
        try? await Task.sleep(for: .seconds(0.3)) // Let the last card fade
        if deck.cards.isEmpty { panel?.orderOut(nil) }
    }

    static func card(at point: NSPoint, in frame: NSRect, _ cards: [AlertDeck.Card]) -> UUID? {
        guard point.x >= frame.minX + inset.left, point.x <= frame.maxX - inset.right else { return nil }
        var down = frame.maxY - inset.top - point.y
        for card in cards {
            if down < 0 { return nil }
            if down <= card.height { return card.id }
            down -= card.height + gap
        }
        return nil
    }

    func make() -> NSPanel {
        let most = CGFloat(AlertDeck.most)
        let frame = NSRect(x: 0, y: 0, width: Self.inset.left + Self.size.width + Self.inset.right,
                           height: Self.inset.top + most * (Self.size.height + Self.line) + (most - 1) * Self.gap + Self.inset.bottom)
        let panel = QuietPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = appName + " alerts"
        let hosting = FirstClickView(rootView: AlertStack(deck: deck, prefs: prefs, open: { [weak self] id in
            guard let self else { return }
            let events = deck.cards.first { $0.id == id }?.events ?? []
            deck.remove(id)
            open(events)
        }))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }
}

private final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClickView: NSHostingView<AlertStack> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct AlertStack: View {
    let deck: AlertDeck
    let prefs: Prefs
    var open: (UUID) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inset = AlertPanel.inset
        VStack(spacing: AlertPanel.gap) {
            ForEach(deck.cards) { card in
                AlertCard(card: card, color: prefs.catColor, hovered: deck.hovered == card.id, open: { open(card.id) }, close: {
                    withAnimation(.easeIn(duration: 0.2)) { deck.remove(card.id) }
                })
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 24)))
            }
        }
        .padding(EdgeInsets(top: inset.top, leading: inset.left, bottom: inset.bottom, trailing: inset.right))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct AlertCard: View {
    let card: AlertDeck.Card
    let color: CatColor
    var hovered = false
    var open: () -> Void = {}
    var close: () -> Void = {}

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: open) {
            HStack(spacing: AlertPanel.side) {
                CatFace(mood: card.mood, color: color, size: AlertPanel.icon)
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.title).font(Theme.bodyMedium).foregroundStyle(Theme.primary).lineLimit(1).frame(height: 18)
                    Text(card.text).font(Theme.body).foregroundStyle(Theme.secondary).lineLimit(2)
                }
                .frame(width: AlertPanel.textWidth, alignment: .leading)
            }
            .padding(.leading, AlertPanel.side).padding(.trailing, AlertPanel.end)
            .frame(width: AlertPanel.size.width, height: card.height)
            .background(shape.fill(Theme.raised).shadow(color: .black.opacity(0.16), radius: 10, y: 4))
            .overlay(shape.strokeBorder(Theme.hairline))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.title + ", " + card.text)
        .accessibilityHint("Opens the window")
        .accessibilityAction(named: "Close", close)
        .overlay(alignment: .topTrailing) {
            if hovered {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.secondary)
                        .frame(width: 20, height: 20).background(Theme.control, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).padding(8).accessibilityLabel("Close")
            }
        }
    }
}
