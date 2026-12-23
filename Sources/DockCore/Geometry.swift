import CoreGraphics

/// A connected display. `bounds` uses global CG coordinates: y grows downwards.
public struct Display: Equatable {
    public let key: String
    public let name: String
    public let bounds: CGRect

    public init(key: String, name: String, bounds: CGRect) {
        self.key = key
        self.name = name
        self.bounds = bounds
    }
}

/// Identical displays may report the same name, or even the same key. Numbers those from left to
/// right, so that each can be recognised in the menu and remembered.
public func distinguished(_ displays: [Display]) -> [Display] {
    func isBefore(_ a: Display, _ b: Display) -> Bool {
        (a.bounds.minX, a.bounds.minY) < (b.bounds.minX, b.bounds.minY)
    }
    return displays.map { display in
        let sameKey = displays.filter { $0.key == display.key }
        let sameName = displays.filter { $0.name == display.name }
        return Display(
            key: sameKey.count > 1 ? "\(display.key)#\(sameKey.filter { isBefore($0, display) }.count + 1)" : display.key,
            name: sameName.count > 1 ? "\(display.name) (\(sameName.filter { isBefore($0, display) }.count + 1))" : display.name,
            bounds: display.bounds)
    }
}

/// Identifies a set of displays regardless of their order, layout or resolution.
public func configurationKey(_ displays: [Display]) -> String {
    displays.map(\.key).sorted().joined(separator: "|")
}

/// A stretch of a display's bottom edge with no other display directly below it.
/// Only there can the pointer stop at the edge and pull the Dock over.
public struct EdgeZone: Equatable {
    /// The pointer is kept this far above the edge. Must exceed `stripHeight`.
    public static let margin: CGFloat = 5
    /// Height of the invisible window that wakes the guard.
    public static let stripHeight: CGFloat = 4
    /// Above this distance from the edge the guard goes back to sleep.
    public static let wakeDistance: CGFloat = 60

    public let minX: CGFloat
    public let maxX: CGFloat
    public let bottom: CGFloat

    public init(minX: CGFloat, maxX: CGFloat, bottom: CGFloat) {
        self.minX = minX
        self.maxX = maxX
        self.bottom = bottom
    }

    @inline(__always)
    func contains(_ point: CGPoint, within distance: CGFloat) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= bottom - distance && point.y <= bottom
    }
}

public func freeBottomZones(of display: Display, among displays: [Display]) -> [EdgeZone] {
    let bounds = display.bounds
    let below = displays
        .filter { $0.key != display.key && abs($0.bounds.minY - bounds.maxY) < 1 }
        .map(\.bounds)
        .sorted { $0.minX < $1.minX }
    var zones: [EdgeZone] = []
    var x = bounds.minX
    for other in below where other.maxX > x && other.minX < bounds.maxX {
        if other.minX > x { zones.append(EdgeZone(minX: x, maxX: other.minX, bottom: bounds.maxY)) }
        x = other.maxX
    }
    if x < bounds.maxX { zones.append(EdgeZone(minX: x, maxX: bounds.maxX, bottom: bounds.maxY)) }
    return zones
}

/// Every edge to protect so that the Dock stays on the display with the key `chosen`.
public func guardedZones(displays: [Display], chosen: String?) -> [EdgeZone] {
    guard displays.count > 1, let chosen, displays.contains(where: { $0.key == chosen }) else { return [] }
    return displays.filter { $0.key != chosen }.flatMap { freeBottomZones(of: $0, among: displays) }
}

/// Where the pointer has to push to summon the Dock, or nil when the whole edge is covered.
/// Stays away from the corners, which may be hot corners.
public func summonPoint(for display: Display, among displays: [Display]) -> CGPoint? {
    guard let zone = freeBottomZones(of: display, among: displays).max(by: { $0.maxX - $0.minX < $1.maxX - $1.minX })
    else { return nil }
    return CGPoint(x: zone.minX + min(200, (zone.maxX - zone.minX) / 2), y: zone.bottom - 1)
}

public enum PointerVerdict: Equatable {
    /// Far from every edge: the guard can go back to sleep.
    case away
    /// Close to an edge, but nothing to correct.
    case near
    /// Touching an edge: the pointer has to be put back at this height.
    case hold(y: CGFloat)
}

public func judge(_ point: CGPoint, zones: [EdgeZone]) -> PointerVerdict {
    var near = false
    for zone in zones where zone.contains(point, within: EdgeZone.wakeDistance) {
        if zone.contains(point, within: EdgeZone.margin) { return .hold(y: zone.bottom - EdgeZone.margin - 1) }
        near = true
    }
    return near ? .near : .away
}
