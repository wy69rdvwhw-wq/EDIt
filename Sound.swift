import Combine
import Foundation

/// Slider frequencies. Packed tightly in the bass on purpose.
enum Bands {
    static let freqs: [Float] = [
        20, 25, 30, 35, 40, 45, 50, 55, 60, 70, 80, 90, 100, 110, 125, 140, 160,
        200, 250, 315, 400, 500, 630, 800, 1000, 1600, 2500, 4000, 6300, 10000, 16000
    ]

    /// Width of each slider in octaves, based on how close its neighbours are.
    static func width(_ i: Int) -> Float {
        let f = freqs
        let low = i > 0 ? f[i - 1] : f[i] * f[i] / f[i + 1]
        let high = i < f.count - 1 ? f[i + 1] : f[i] * f[i] / f[i - 1]
        return max(0.35, log2(high / low) / 2 * 1.2)
    }
}

struct SoundSettings: Codable, Equatable {
    var gains = [Float](repeating: 0, count: Bands.freqs.count)
    var sub: Float = 0
    var puff: Float = 0
    var punch: Float = 0
    var clarity: Float = 0
    var speed: Float = 1
    var reverb: Float = 0
    var volume: Float = 0
    var autoHeadroom = false
}

struct Preset: Codable, Identifiable {
    var name: String
    var gains: [Float]
    var sub: Float
    var puff: Float
    var punch: Float
    var clarity: Float
    var id: String { name }

    /// `dips` maps a slider frequency to a gain in dB.
    static func make(_ name: String, sub: Float, puff: Float, punch: Float, clarity: Float,
                     dips: [Float: Float] = [:]) -> Preset {
        Preset(name: name, gains: Bands.freqs.map { dips[$0] ?? 0 },
               sub: sub, puff: puff, punch: punch, clarity: clarity)
    }

    static let builtIn: [Preset] = [
        make("Flat", sub: 0, puff: 0, punch: 0, clarity: 0),
        make("Bass", sub: 5, puff: 5, punch: 2, clarity: 0),
        make("Extreme", sub: 10, puff: 9, punch: 5, clarity: 0),
        make("Punchy", sub: 1, puff: 2, punch: 8, clarity: 2),
        make("Deep rumble", sub: 9, puff: 3, punch: 0, clarity: 0),
        make("Clean bass", sub: 2, puff: 4, punch: 3, clarity: 4),
        make("Blurry", sub: 4, puff: 6, punch: 0, clarity: -4, dips: [250: 3, 315: 3])
    ]
}

/// Holds the sound settings, saves them and passes changes to the player.
final class SoundModel: ObservableObject {
    @Published var s: SoundSettings {
        didSet {
            save(s, "sound")
            onChange?(s)
        }
    }
    @Published var saved: [Preset] {
        didSet { save(saved, "presets") }
    }
    var onChange: ((SoundSettings) -> Void)? {
        didSet { onChange?(s) }
    }

    init() {
        var loaded = Self.load(SoundSettings.self, "sound") ?? SoundSettings()
        if loaded.gains.count != Bands.freqs.count { loaded.gains = SoundSettings().gains }
        loaded.speed = 1
        s = loaded
        saved = Self.load([Preset].self, "presets") ?? []
    }

    func apply(_ p: Preset) {
        var n = s
        n.gains = p.gains.count == Bands.freqs.count ? p.gains : SoundSettings().gains
        n.sub = p.sub
        n.puff = p.puff
        n.punch = p.punch
        n.clarity = p.clarity
        s = n
    }

    func savePreset(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        saved.removeAll { $0.name == clean }
        saved.append(Preset(name: clean, gains: s.gains, sub: s.sub, puff: s.puff,
                            punch: s.punch, clarity: s.clarity))
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Estimates the combined EQ curve, used for the graph and to prevent clipping.
enum Response {
    enum Kind { case peak, lowShelf, highShelf }

    struct Filter {
        let kind: Kind
        let freq: Float
        let width: Float
        let gain: Float
    }

    static func filters(_ s: SoundSettings) -> [Filter] {
        var list = Bands.freqs.indices.map {
            Filter(kind: .peak, freq: Bands.freqs[$0], width: Bands.width($0), gain: s.gains[$0])
        }
        list.append(Filter(kind: .lowShelf, freq: 45, width: 1, gain: s.sub))
        list.append(Filter(kind: .peak, freq: 70, width: 1.4, gain: s.puff))
        list.append(Filter(kind: .peak, freq: 110, width: 1, gain: s.punch))
        list.append(Filter(kind: .highShelf, freq: 3000, width: 1, gain: s.clarity))
        return list
    }

    static func decibels(_ filters: [Filter], at hz: Double) -> Double {
        let rate = 44100.0
        let w = 2 * Double.pi * hz / rate
        var total = 0.0
        for f in filters where f.gain != 0 {
            let a = pow(10, Double(f.gain) / 40)
            let w0 = 2 * Double.pi * Double(f.freq) / rate
            let c = cos(w0), sn = sin(w0)
            let b0, b1, b2, a0, a1, a2: Double
            switch f.kind {
            case .peak:
                let alpha = sn * sinh(log(2) / 2 * Double(f.width) * w0 / sn)
                b0 = 1 + alpha * a
                b1 = -2 * c
                b2 = 1 - alpha * a
                a0 = 1 + alpha / a
                a1 = -2 * c
                a2 = 1 - alpha / a
            case .lowShelf, .highShelf:
                let sign: Double = f.kind == .lowShelf ? 1 : -1
                let k = 2 * sqrt(a) * sn / 2 * sqrt(2)
                b0 = a * ((a + 1) - sign * (a - 1) * c + k)
                b1 = sign * 2 * a * ((a - 1) - sign * (a + 1) * c)
                b2 = a * ((a + 1) - sign * (a - 1) * c - k)
                a0 = (a + 1) + sign * (a - 1) * c + k
                a1 = -sign * 2 * ((a - 1) + sign * (a + 1) * c)
                a2 = (a + 1) + sign * (a - 1) * c - k
            }
            let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
            let nr = b0 + b1 * c1 + b2 * c2, ni = b1 * s1 + b2 * s2
            let dr = a0 + a1 * c1 + a2 * c2, di = a1 * s1 + a2 * s2
            total += 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
        }
        return total
    }

    /// Frequencies spread evenly on a log scale from 20 Hz to 20 kHz.
    static let points: [Double] = (0..<160).map { 20 * pow(1000, Double($0) / 159) }

    static func peak(_ s: SoundSettings) -> Float {
        let f = filters(s)
        let top = points.map { decibels(f, at: $0) }.max() ?? 0
        return Float(max(0, top))
    }
}
