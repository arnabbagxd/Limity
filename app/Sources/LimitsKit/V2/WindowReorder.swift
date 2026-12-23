import Foundation

/// The maths behind dragging a row: where it would land, and how far every row must shift.
struct WindowReorder: Equatable {
    let ids: [String]
    let heights: [CGFloat]
    let from: Int
    var translation: CGFloat = 0
    var target: Int

    init?(_ id: String, ids: [String], heights: [String: CGFloat]) {
        let sizes = ids.compactMap { heights[$0] }
        guard let index = ids.firstIndex(of: id), sizes.count == ids.count else { return nil }
        self.ids = ids; self.heights = sizes; from = index; target = index
    }

    var id: String { ids[from] }

    /// The same drag after the pointer has moved this far from where it started. The row can't leave the list.
    func dragged(by distance: CGFloat) -> Self {
        var next = self
        let above = heights[..<from].reduce(0, +), below = heights[(from + 1)...].reduce(0, +)
        next.translation = min(max(distance, -above), below)
        next.target = from
        // A neighbour gives way once the leading edge passes its middle.
        var gap: CGFloat = 0
        for index in ids.indices.dropFirst(from + 1) {
            if next.translation > gap + heights[index] / 2 { next.target = index }
            gap += heights[index]
        }
        gap = 0
        for index in ids.indices.prefix(from).reversed() {
            if -next.translation > gap + heights[index] / 2 { next.target = index }
            gap += heights[index]
        }
        return next
    }

    func offset(of id: String) -> CGFloat {
        guard let index = ids.firstIndex(of: id) else { return 0 }
        if index == from { return translation }
        if index > from, index <= target { return -heights[from] }
        if index < from, index >= target { return heights[from] }
        return 0
    }

    /// How far the dropped row still is from its new place.
    var remaining: CGFloat {
        let travelled = target > from ? heights[(from + 1)...target].reduce(0, +) : -heights[target..<from].reduce(0, +)
        return translation - travelled
    }
}
