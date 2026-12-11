// The menu visibility rules shared by section and detail scroll observers.
public enum ScrollTop {
    public static let topTolerance = 1.0
    public static let collapseDistance = 16.0

    public static func returned(previous: Double, position: Double) -> Bool {
        previous > topTolerance && position <= topTolerance
    }

    public static func movedDown(from start: Double, to position: Double) -> Bool {
        position - start >= collapseDistance
    }
}
