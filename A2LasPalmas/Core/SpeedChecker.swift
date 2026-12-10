import Foundation

/// Avisa de exceso de velocidad cuando OpenStreetMap tiene "maxspeed" para el tramo.
/// Si el tramo no tiene límite cartografiado, NO evalúa (no se inventa el límite).
final class SpeedChecker {
    private let segments: [SpeedSegment]
    var toleranceKmh: Double = 3      // margen por error de la velocidad GPS
    var minSeconds: Double = 3
    private var overSince: Date?
    private var maxOver: Double = 0
    private var reported = false
    private var currentLimit: Double?

    init(segments: [SpeedSegment]) { self.segments = segments.sorted { $0.s0 < $1.s0 } }

    func limit(at s: Double) -> Double? {
        var lo = 0, hi = segments.count - 1
        while lo <= hi {
            let m = (lo + hi) / 2
            if s < segments[m].s0 { hi = m - 1 } else if s > segments[m].s1 { lo = m + 1 } else { return segments[m].kmh }
        }
        return nil
    }

    /// Devuelve un evento cuando se confirma un exceso (una vez por episodio).
    func update(s: Double, kmh: Double, time: Date) -> SpeedEvent? {
        let lim = limit(at: s)
        if lim != currentLimit { currentLimit = lim; overSince = nil; reported = false; maxOver = 0 }
        guard let limit = lim else { return nil }
        if kmh > limit + toleranceKmh {
            if overSince == nil { overSince = time; maxOver = kmh }
            maxOver = max(maxOver, kmh)
            if !reported, let since = overSince, time.timeIntervalSince(since) >= minSeconds {
                reported = true
                return SpeedEvent(s: s, limit: limit, maxKmh: maxOver, seconds: time.timeIntervalSince(since),
                                  message: "Exceso de velocidad: \(Int(kmh.rounded())) kilómetros por hora en vía de \(Int(limit)).", date: time)
            }
        } else if kmh < limit {
            overSince = nil; reported = false; maxOver = 0
        }
        return nil
    }
}
