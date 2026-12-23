import QuartzCore

// A scrollable axis belongs to the underlying view for the whole gesture.
struct PageSwipe {
    enum Result: Equatable {
        case pass, consume, turn(Int, CATransitionSubtype)
    }

    var horizontal = true
    var vertical = true
    private enum State { case deciding, horizontal, vertical, scrolling, turned }
    private var state = State.deciding
    private var distance = CGPoint.zero

    var momentum: Result {
        switch state {
        case .deciding, .scrolling: return .pass
        case .horizontal, .vertical, .turned: return .consume
        }
    }

    // Discrete AppKit swipes have the opposite sign to scrolling deltas.
    func discrete(x: CGFloat, y: CGFloat) -> Result {
        guard let axis = axis(x: x, y: y) else { return .pass }
        return turn(axis, forward: (axis == .horizontal ? x : y) > 0)
    }

    private func turn(_ axis: State, forward: Bool) -> Result {
        let edge: CATransitionSubtype = axis == .vertical
            ? (forward ? .fromBottom : .fromTop)
            : (forward ? .fromRight : .fromLeft)
        return .turn(forward ? 1 : -1, edge)
    }

    private func axis(x: CGFloat, y: CGFloat) -> State? {
        if horizontal && abs(x) > 2 * abs(y) { return .horizontal }
        if vertical && abs(y) > 2 * abs(x) { return .vertical }
        return nil
    }

    mutating func move(x: CGFloat, y: CGFloat) -> Result {
        if state == .turned || state == .scrolling { return momentum }
        distance.x += x
        distance.y += y
        if state == .deciding {
            let axis = axis(x: distance.x, y: distance.y)
            guard max(abs(distance.x), abs(distance.y)) >= 6 else {
                return axis == nil ? .pass : .consume
            }
            state = axis ?? .scrolling
            if state == .scrolling { return .pass }
        }
        let delta = state == .horizontal ? distance.x : distance.y
        guard abs(delta) >= 40 else { return .consume }
        defer { state = .turned }
        return turn(state, forward: delta < 0)
    }
}
