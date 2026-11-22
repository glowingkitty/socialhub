// Parses SVG path data ("M10 10h5a2 2 0 01-2 2z") into absolute move/line/cubic/close
// commands, so the app can draw the web's vector glyphs (platform icons from simple-icons,
// the teardrop place pin) as SwiftUI shapes. Arcs and quadratic curves become cubics.
//
// Web counterparts: frontend/src/lib/components/PlatformIcon.tsx (glyph paths),
// frontend/src/lib/map-pin-svg.ts (place pin)
import Foundation

public struct SVGPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public enum SVGPathCommand: Hashable, Sendable {
    case move(SVGPoint)
    case line(SVGPoint)
    case cubic(SVGPoint, SVGPoint, SVGPoint)
    case close
}

public enum SVGPath {
    public static func parse(_ data: String) -> [SVGPathCommand] {
        var scanner = Tokens(Array(data.unicodeScalars))
        var commands: [SVGPathCommand] = []
        var current = SVGPoint(0, 0)
        var start = SVGPoint(0, 0)
        var lastControl: SVGPoint?
        var lastQuad: SVGPoint?
        var command: Unicode.Scalar = "M"

        while true {
            scanner.skipSeparators()
            guard let next = scanner.peek() else { break }
            if next.properties.isAlphabetic && next != "e" && next != "E" {
                command = next
                scanner.advance()
                if command == "Z" || command == "z" {
                    commands.append(.close)
                    current = start
                    lastControl = nil; lastQuad = nil
                    continue
                }
            } else if command == "Z" || command == "z" {
                return commands
            }
            let relative = command.properties.isLowercase
            let base = relative ? current : SVGPoint(0, 0)
            func point(_ x: Double, _ y: Double) -> SVGPoint { SVGPoint(base.x + x, base.y + y) }

            switch command {
            case "M", "m":
                guard let x = scanner.number(), let y = scanner.number() else { return commands }
                current = point(x, y); start = current
                commands.append(.move(current))
                command = relative ? "l" : "L"
                lastControl = nil; lastQuad = nil
            case "L", "l":
                guard let x = scanner.number(), let y = scanner.number() else { return commands }
                current = point(x, y)
                commands.append(.line(current))
                lastControl = nil; lastQuad = nil
            case "H", "h":
                guard let x = scanner.number() else { return commands }
                current = SVGPoint(relative ? current.x + x : x, current.y)
                commands.append(.line(current))
                lastControl = nil; lastQuad = nil
            case "V", "v":
                guard let y = scanner.number() else { return commands }
                current = SVGPoint(current.x, relative ? current.y + y : y)
                commands.append(.line(current))
                lastControl = nil; lastQuad = nil
            case "C", "c":
                guard let x1 = scanner.number(), let y1 = scanner.number(), let x2 = scanner.number(),
                      let y2 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return commands }
                let c1 = point(x1, y1), c2 = point(x2, y2), end = point(x, y)
                commands.append(.cubic(c1, c2, end))
                current = end; lastControl = c2; lastQuad = nil
            case "S", "s":
                guard let x2 = scanner.number(), let y2 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return commands }
                let c1 = lastControl.map { SVGPoint(2 * current.x - $0.x, 2 * current.y - $0.y) } ?? current
                let c2 = point(x2, y2), end = point(x, y)
                commands.append(.cubic(c1, c2, end))
                current = end; lastControl = c2; lastQuad = nil
            case "Q", "q":
                guard let x1 = scanner.number(), let y1 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return commands }
                let control = point(x1, y1), end = point(x, y)
                commands.append(quadratic(from: current, control: control, to: end))
                current = end; lastQuad = control; lastControl = nil
            case "T", "t":
                guard let x = scanner.number(), let y = scanner.number() else { return commands }
                let control = lastQuad.map { SVGPoint(2 * current.x - $0.x, 2 * current.y - $0.y) } ?? current
                let end = point(x, y)
                commands.append(quadratic(from: current, control: control, to: end))
                current = end; lastQuad = control; lastControl = nil
            case "A", "a":
                guard let rx = scanner.number(), let ry = scanner.number(), let rotation = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(),
                      let x = scanner.number(), let y = scanner.number() else { return commands }
                let end = point(x, y)
                commands.append(contentsOf: arc(from: current, to: end, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep))
                current = end; lastControl = nil; lastQuad = nil
            default:
                return commands
            }
        }
        return commands
    }

    static func quadratic(from start: SVGPoint, control: SVGPoint, to end: SVGPoint) -> SVGPathCommand {
        let c1 = SVGPoint(start.x + 2.0 / 3.0 * (control.x - start.x), start.y + 2.0 / 3.0 * (control.y - start.y))
        let c2 = SVGPoint(end.x + 2.0 / 3.0 * (control.x - end.x), end.y + 2.0 / 3.0 * (control.y - end.y))
        return .cubic(c1, c2, end)
    }

    /// Endpoint arc → cubic segments (SVG 1.1 implementation notes, F.6.5).
    static func arc(from p0: SVGPoint, to p1: SVGPoint, rx rxIn: Double, ry ryIn: Double, rotation: Double,
                    large: Bool, sweep: Bool) -> [SVGPathCommand] {
        if p0 == p1 { return [] }
        var rx = abs(rxIn), ry = abs(ryIn)
        if rx == 0 || ry == 0 { return [.line(p1)] }
        let phi = rotation * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1p = cosPhi * dx + sinPhi * dy
        let y1p = -sinPhi * dx + cosPhi * dy
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 { rx *= lambda.squareRoot(); ry *= lambda.squareRoot() }
        let numerator = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var factor = denominator == 0 ? 0 : (max(0, numerator) / denominator).squareRoot()
        if large == sweep { factor = -factor }
        let cxp = factor * rx * y1p / ry
        let cyp = -factor * ry * x1p / rx
        let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let value = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
            return value
        }
        let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var delta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }

        let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(segments)
        let k = 4.0 / 3.0 * tan(step / 4)
        var commands: [SVGPathCommand] = []
        var theta = theta1
        func ellipsePoint(_ t: Double) -> SVGPoint {
            let x = rx * cos(t), y = ry * sin(t)
            return SVGPoint(cx + cosPhi * x - sinPhi * y, cy + sinPhi * x + cosPhi * y)
        }
        func derivative(_ t: Double) -> SVGPoint {
            let x = -rx * sin(t), y = ry * cos(t)
            return SVGPoint(cosPhi * x - sinPhi * y, sinPhi * x + cosPhi * y)
        }
        for index in 0..<segments {
            let next = theta + step
            let a = ellipsePoint(theta), b = ellipsePoint(next)
            let da = derivative(theta), db = derivative(next)
            let c1 = SVGPoint(a.x + k * da.x, a.y + k * da.y)
            let c2 = SVGPoint(b.x - k * db.x, b.y - k * db.y)
            commands.append(.cubic(c1, c2, index == segments - 1 ? p1 : b))
            theta = next
        }
        return commands
    }

    struct Tokens {
        let scalars: [Unicode.Scalar]
        var index = 0
        init(_ scalars: [Unicode.Scalar]) { self.scalars = scalars }

        func peek() -> Unicode.Scalar? { index < scalars.count ? scalars[index] : nil }
        mutating func advance() { index += 1 }

        mutating func skipSeparators() {
            while let scalar = peek(), scalar == " " || scalar == "," || scalar == "\n" || scalar == "\t" || scalar == "\r" { advance() }
        }

        /// One arc flag: a single "0" or "1", which may touch the next number ("01-5").
        mutating func flag() -> Bool? {
            skipSeparators()
            guard let scalar = peek(), scalar == "0" || scalar == "1" else { return nil }
            advance()
            return scalar == "1"
        }

        mutating func number() -> Double? {
            skipSeparators()
            let begin = index
            if let sign = peek(), sign == "+" || sign == "-" { advance() }
            var digits = false, dot = false
            while let scalar = peek() {
                if ("0"..."9").contains(scalar) { digits = true; advance() }
                else if scalar == "." && !dot { dot = true; advance() }
                else { break }
            }
            if digits, let e = peek(), e == "e" || e == "E" {
                let save = index
                advance()
                if let sign = peek(), sign == "+" || sign == "-" { advance() }
                var expDigits = false
                while let scalar = peek(), ("0"..."9").contains(scalar) { expDigits = true; advance() }
                if !expDigits { index = save }
            }
            guard digits else { index = begin; return nil }
            var text = ""
            text.unicodeScalars.append(contentsOf: scalars[begin..<index])
            return Double(text)
        }
    }
}
