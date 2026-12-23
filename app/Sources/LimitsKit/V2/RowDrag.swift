import AppKit
import SwiftUI

/// Dragging a row to a new place, for the Overview's list and the sidebar.
@MainActor @Observable final class RowDrag {
    private(set) var move: WindowReorder?
    /// The dropped row on its way into place
    private var landing: (id: String, offset: CGFloat)?
    /// Escape was pressed, so the rest of this drag does nothing
    @ObservationIgnored private var escaped = false
    @ObservationIgnored private var escapeMonitor: Any?

    static func motion(_ reduced: Bool) -> Animation? { reduced ? nil : .snappy(duration: 0.22) }

    func lifts(_ id: String) -> Bool { move?.id == id }
    func offset(_ id: String) -> CGFloat { move?.offset(of: id) ?? (landing?.id == id ? landing!.offset : 0) }
    /// The dragged row stays above the others until it is in place.
    func depth(_ id: String) -> Double { lifts(id) || landing?.id == id ? 1 : 0 }

    /// The list stays still while a row is being dragged, even if new readings arrive.
    func still<Item>(_ current: [Item], id: (Item) -> String) -> [Item] {
        guard let move else { return current }
        let kept = move.ids.compactMap { wanted in current.first { id($0) == wanted } }
        return kept.count == current.count ? kept : current
    }

    /// `space` is the list's coordinate space. `drop` runs when the row lands somewhere new.
    func gesture(_ id: String, _ ids: [String], _ heights: [String: CGFloat], in space: String, pressing: GestureState<Bool>,
                 _ motion: Animation?, drop: @escaping (WindowReorder) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(space))
            .updating(pressing) { _, state, _ in state = true }
            .onChanged { value in
                guard !self.escaped else { return }
                if self.move == nil {
                    guard let start = WindowReorder(id, ids: ids, heights: heights) else { return }
                    self.watchEscape(motion)
                    withAnimation(motion) { self.move = start }
                }
                guard let next = self.move?.dragged(by: value.translation.height) else { return }
                if next.target != self.move?.target { withAnimation(motion) { self.move?.target = next.target } }
                self.move?.translation = next.translation
            }
            .onEnded { _ in self.land(motion, drop) }
    }

    private func land(_ motion: Animation?, _ drop: (WindowReorder) -> Void) {
        guard let move else { return }
        // First swap the order with every row staying where it is on screen, then let the dropped row settle.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            if move.target != move.from { drop(move) }
            landing = (move.id, move.remaining)
            self.move = nil
        }
        Task { withAnimation(motion) { landing = nil } }
    }

    private func watchEscape(_ motion: Animation?) {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            self.escaped = true
            withAnimation(motion) { self.move = nil }
            return nil
        }
    }

    /// The button is up, or the list is gone.
    func end(_ motion: Animation?) {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        escaped = false
        if move != nil { withAnimation(motion) { move = nil } }
    }
}
