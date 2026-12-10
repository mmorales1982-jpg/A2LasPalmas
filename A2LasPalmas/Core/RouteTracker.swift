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
    private var goodTime: Date = .distantPast
    private var candidateS: Double?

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
                s = r.s; lateral = r.dist; located = true; goodTime = time
            }
            return .none
        }

        // Búsqueda local: un poco hacia atrás (jitter) y hacia delante.
        let maxAdvance = 40 + max(speedMS, 8) * dt * 2
        let local = geo.project(p, sMin: s - 60, sMax: s + maxAdvance, heading: heading, maxHeadingDiff: 100)
        if let r = local, r.dist <= onRouteTolerance + (offRoute ? -10 : 0) {
            s = max(s - 20, r.s)   // no retroceder más de 20 m por ruido
            lateral = r.dist
            offCount = 0; candidateS = nil; goodTime = time
            if offRoute { offRoute = false; return .backOnRoute }
            return .none
        }

        // Reenganche: solo hasta donde ha podido llegar desde el último fijo bueno, confirmado con 2 fijos
        // seguidos. Si lleva > 45 s perdido, busca en toda la ruta (rumbo compatible).
        let sinceGood = max(1, time.timeIntervalSince(goodTime))
        let reach = s + 60 + max(speedMS, 10) * sinceGood * 1.5
        let lost = offRoute && sinceGood > 45 && heading != nil
        let cand = lost ? geo.project(p, heading: heading, maxHeadingDiff: 45)
                        : geo.project(p, sMin: s - 100, sMax: reach, heading: heading, maxHeadingDiff: 60)
        if let g = cand, g.dist <= 25 {
            let confirmed = candidateS.map { abs(g.s - ($0 + max(speedMS, 0) * dt)) < 40 } ?? false
            candidateS = g.s
            if confirmed {
                s = g.s; lateral = g.dist; offCount = 0; candidateS = nil; goodTime = time
                if offRoute { offRoute = false; return .backOnRoute }
                return .none
            }
        } else { candidateS = nil }

        lateral = local?.dist ?? 999
        offCount += 1
        if !offRoute && offCount >= offRouteFixes { offRoute = true; return .wentOffRoute }
        return .none
    }

    var finished: Bool { located && s >= geo.total - 25 }
}
