import Foundation

/// Shared by person and contact profile views. A content swipe travels at most one page,
/// while the tab strip can travel across several labels with different widths.
public enum ProfilePaging {
    public static let edgeInset: CGFloat = 24

    public static func acceptsPan(startX: CGFloat, dx: CGFloat, dy: CGFloat) -> Bool {
        startX >= edgeInset && abs(dx) > abs(dy) * 1.35
    }

    public static func page(start: Int, travel: CGFloat, width: CGFloat, count: Int) -> CGFloat {
        min(CGFloat(min(start + 1, count - 1)), max(CGFloat(max(0, start - 1)),
            CGFloat(start) - travel / max(1, width)))
    }

    public static func destination(start: Int, travel: CGFloat, velocity: CGFloat, width: CGFloat, count: Int) -> Int {
        let flick = abs(travel) >= 24 && abs(velocity) >= 450 && travel * velocity > 0
        guard abs(travel) >= min(80, width * 0.22) || flick else { return start }
        return max(0, min(count - 1, start + (travel < 0 ? 1 : -1)))
    }

    public static func page(at centre: CGFloat, centres: [CGFloat]) -> CGFloat {
        guard let last = centres.indices.last else { return 0 }
        guard let right = centres.firstIndex(where: { $0 >= centre }) else { return CGFloat(last) }
        guard right > 0 else { return 0 }
        let left = centres[right - 1]
        return CGFloat(right - 1) + (centre - left) / (centres[right] - left)
    }

    public static func centre(at page: CGFloat, centres: [CGFloat]) -> CGFloat {
        let left = Int(page.rounded(.down))
        let right = Int(page.rounded(.up))
        guard centres.indices.contains(left), centres.indices.contains(right) else { return 0 }
        return centres[left] + (centres[right] - centres[left]) * (page - CGFloat(left))
    }
}
