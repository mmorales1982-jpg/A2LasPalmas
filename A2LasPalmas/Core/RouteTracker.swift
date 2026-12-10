import Foundation

/// Sigue la posición sobre la ruta: distancia recorrida, salida de ruta y reincorporación.
final class RouteTracker {
    let geo: RouteGeometry
    private(set) var s: Double = 0
    private(set) var located = false
    private(set) var offRoute = false
    private(set) var lateral: Double = 0
    private var offCount = 0
    private var lastTime: Date?

    /// Distancia lateral máxima para considerarse en ruta (m). Error GPS típico en ciudad: 5–15 m.
    var onRouteTolerance: Double = 35
    /// Fijos consecutivos fuera de tolerancia antes de declarar "fuera de ruta".
    var offRouteFixes: Int = 4

    init(geo: RouteGeometry) { self.geo = geo }

    enum Event { case none, wentOffRoute, backOnRoute }

    /// - Parameters:
    ///   - heading: rumbo GPS (grados) si es válido y la velocidad > ~2 m/s; si no, nil.
    ///   - speedMS: velocidad (m/s); time: instante del fijo. Limitan cuánto puede avanzar el
    ///     seguimiento entre fijos, para no saltar a una pasada posterior por el mismo sitio.
    func update(_ p: LatLon, accuracy: Double, heading: Double?, speedMS: Double, time: Date) -> Event {
        let dt = max(1.0, lastTime.map { time.timeIntervalSince($0) } ?? 1.0)
        lastTime = time
        // Fijos de muy mala precisión no mueven el seguimiento.
        if accuracy > 60 { return .none }

        if !located {
            // Primera localización: la más cercana con rumbo compatible, priorizando el inicio.
            let window = geo.project(p, sMin: 0, sMax: 400, heading: heading)
            let global = geo.project(p, heading: heading)
            let pick = (window != nil && window!.dist <= onRouteTolerance) ? window : global
            if let r = pick, r.dist <= onRouteTolerance + 15 {
                s = r.s; lateral = r.dist; located = true
            }
            return .none
        }

        // Búsqueda local: un poco hacia atrás (jitter) y hacia delante.
        let maxAdvance = 40 + max(speedMS, 8) * dt * 2
        let local = geo.project(p, sMin: s - 60, sMax: s + maxAdvance, heading: heading, maxHeadingDiff: 100)
        if let r = local, r.dist <= onRouteTolerance + (offRoute ? -10 : 0) {
            s = max(s - 20, r.s)   // no retroceder más de 20 m por ruido
            lateral = r.dist
            offCount = 0
            if offRoute { offRoute = false; return .backOnRoute }
            return .none
        }

        // Si está fuera, intentar reincorporación en cualquier punto posterior con rumbo compatible.
        if let g = geo.project(p, sMin: s - 100, heading: heading, maxHeadingDiff: 60), g.dist <= 25 {
            s = g.s; lateral = g.dist; offCount = 0
            if offRoute { offRoute = false; return .backOnRoute }
            return .none
        }

        lateral = local?.dist ?? 999
        offCount += 1
        if !offRoute && offCount >= offRouteFixes { offRoute = true; return .wentOffRoute }
        return .none
    }

    var finished: Bool { located && s >= geo.total - 25 }
}
