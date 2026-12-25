import Foundation

public struct RGB: Equatable, Sendable {
    public var red: Double, green: Double, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : hex[...]
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    public var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
}

public enum Palette {
    /// The colour a cover "reads" as: pixels vote by saturation, then the winner is lifted until it is legible on black.
    /// `rgba` is 8-bit RGBA. Near-grey covers return a soft white.
    public static func tint(rgba: [UInt8]) -> RGB {
        var buckets = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var count = 0.0
        for i in stride(from: 0, to: rgba.count - 3, by: 4) {
            let r = Double(rgba[i]) / 255, g = Double(rgba[i + 1]) / 255, b = Double(rgba[i + 2]) / 255
            count += 1
            let high = max(r, g, b), low = min(r, g, b), chroma = high - low
            guard chroma > 0.12, high > 0.18 else { continue }
            var hue = high == r ? (g - b) / chroma : high == g ? 2 + (b - r) / chroma : 4 + (r - g) / chroma
            if hue < 0 { hue += 6 }
            let index = min(11, Int(hue * 2))
            let weight = chroma * high
            buckets[index].weight += weight
            buckets[index].r += r * weight
            buckets[index].g += g * weight
            buckets[index].b += b * weight
        }
        let neutral = RGB(red: 0.92, green: 0.92, blue: 0.94)
        guard count > 0, let best = buckets.max(by: { $0.weight < $1.weight }), best.weight / count > 0.015 else { return neutral }
        return legible(RGB(red: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight))
    }

    static func legible(_ color: RGB, minimum: Double = 0.48) -> RGB {
        let l = color.luminance
        guard l < minimum else { return color }
        let mix = (minimum - l) / (1 - l)
        return RGB(red: color.red + (1 - color.red) * mix, green: color.green + (1 - color.green) * mix,
                   blue: color.blue + (1 - color.blue) * mix)
    }
}
