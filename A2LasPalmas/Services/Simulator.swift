import Foundation

/// Conducción simulada sobre la ruta, para probar la app en casa o en el simulador de Xcode.
/// Para en los STOP (y comete un error a propósito en uno de cada tres) y reduce en los Ceda.
@MainActor
final class Simulator {
    typealias Emit = (_ p: LatLon, _ kmh: Double, _ heading: Double, _ t: Date) -> Void

    private var timer: Timer?
    private var s: Double = 0
    private var v: Double = 0          // m/s
    private var clock = Date()
    private var holdUntil: Date?
    private var handled = Set<String>()
    private var stopCounter = 0
    private var geo: RouteGeometry?
    private var signs: [RouteSign] = []
    private var emit: Emit?
    let speedFactor: Double
    private let dt = 1.0

    init(speedFactor: Double = 1) { self.speedFactor = speedFactor }

    func start(geo: RouteGeometry, signs: [RouteSign], emit: @escaping Emit) {
        stop()
        self.geo = geo; self.signs = signs.sorted { $0.s < $1.s }; self.emit = emit
        s = 0; v = 0; clock = Date(); holdUntil = nil; handled = []; stopCounter = 0
        timer = Timer.scheduledTimer(withTimeInterval: dt / speedFactor, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard let geo, let emit else { return }
        clock = clock.addingTimeInterval(dt)
        var target = 9.0   // ~32 km/h
        if let next = signs.first(where: { $0.s > s - 5 && !handled.contains($0.id) }) {
            let d = next.s - s
            if next.sign.kind == .stop {
                let rolling = stopCounter % 3 == 2          // error intencionado: no detenerse
                if d < 40 { target = rolling ? 2.5 : max(0, min(target, (d - 2) * 0.6)) }
                if !rolling && d <= 3 {
                    if holdUntil == nil { holdUntil = clock.addingTimeInterval(3) }
                    if let h = holdUntil, clock < h { target = 0; v = 0 } else {
                        handled.insert(next.id); holdUntil = nil; stopCounter += 1
                    }
                }
                if rolling && d < 0.5 { handled.insert(next.id); stopCounter += 1 }
            } else {
                if d < 35 { target = 3.3 }                  // ~12 km/h
                if d < 0.5 { handled.insert(next.id) }
            }
        }
        if holdUntil != nil && target == 0 {
            v = 0
        } else {
            v = target > v ? min(target, v + 1.5 * dt) : max(target, v - 2.5 * dt)
        }
        s += v * dt
        let p = geo.point(at: s)
        let noisy = LatLon(lat: p.lat + Double.random(in: -2...2) / 111_132,
                           lon: p.lon + Double.random(in: -2...2) / 98_000)
        emit(noisy, v * 3.6, geo.bearing(at: s), clock)
        if s >= geo.total { stop() }
    }

    func stop() { timer?.invalidate(); timer = nil }
}
