import CoreGraphics

/// The arithmetic of dragging one row in a list of equal rows. Positions are measured in the list.
struct PopoverReorder: Equatable {
    let count: Int
    let from: Int
    let rowHeight: CGFloat
    /// How far the pointer has moved since the drag began
    var pointer: CGFloat = 0

    /// How far the lifted row moves. It never leaves the list.
    var translation: CGFloat {
        min(max(pointer, -CGFloat(from) * rowHeight), CGFloat(count - 1 - from) * rowHeight)
    }

    /// Where the row lands if it is dropped now.
    var target: Int { from + Int((translation / rowHeight).rounded()) }

    /// How far a row is drawn from its resting place, so the others open a gap.
    func offset(_ index: Int) -> CGFloat {
        if index == from { return translation }
        if index > from, index <= target { return -rowHeight }
        if index < from, index >= target { return rowHeight }
        return 0
    }
}
