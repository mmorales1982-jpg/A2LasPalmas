import Foundation

/// Decide qué señales (de OSM o añadidas por el usuario) afectan a la ruta y en qué punto.
///
/// Criterios (heurísticos, documentados para poder auditarlos):
///  1. La señal debe estar a ≤ 12 m (OSM) o ≤ 18 m (usuario) de la línea de la ruta.
///  2. OSM, nodo sobre una vía: la vía que contiene el nodo debe ir en la misma dirección
///     que la ruta (±40°) o contraria (±40°). Si es transversal, es de la calle que cruza → se descarta.
///  3. OSM con direction=forward/backward: solo aplica en el sentido indicado respecto a la vía.
///  4. OSM sin dirección: aplica si hay una intersección de la ruta 0–45 m por delante
///     y no está justo detrás de otra intersección (señal del sentido contrario).
///  5. Usuario: aplica si el rumbo de la ruta coincide (±60°) con el rumbo guardado.
enum SignMatcher {
    static func match(signs: [TrafficSign], hidden: Set<String>, geo: RouteGeometry) -> [RouteSign] {
        let ints = geo.route.intersections.sorted()
        var out: [RouteSign] = []
        for sign in signs where !hidden.contains(sign.id) {
            let p = LatLon(lat: sign.lat, lon: sign.lon)
            let maxD = sign.origin == .user ? 18.0 : 12.0
            for pass in geo.passes(near: p, maxDist: maxD) {
                if applies(sign, pass: pass, intersections: ints) {
                    out.append(RouteSign(sign: sign, s: pass.s, lateral: pass.dist))
                }
            }
        }
        // Quitar duplicados del mismo tipo a < 20 m (p. ej. señal a ambos lados).
        out.sort { $0.s < $1.s }
        var dedup: [RouteSign] = []
        for r in out {
            if let last = dedup.last, last.sign.kind == r.sign.kind, r.s - last.s < 20 { continue }
            dedup.append(r)
        }
        return dedup
    }

    static func applies(_ sign: TrafficSign, pass: RouteProjection, intersections: [Double]) -> Bool {
        if sign.origin == .user {
            guard let b = sign.appliesBearing else { return true }
            return Geo.angleDiff(b, pass.bearing) <= 60
        }
        var travelsWithWay: Bool? = nil
        if !sign.wayBearings.isEmpty {
            var aligned = false
            for wb in sign.wayBearings {
                let d = Geo.angleDiff(wb, pass.bearing)
                if d <= 40 { aligned = true; travelsWithWay = true; break }
                if d >= 140 { aligned = true; travelsWithWay = false; break }
            }
            if !aligned { return false }  // señal de la calle transversal
        }
        if let dir = sign.directionTag?.lowercased(), let tw = travelsWithWay {
            if dir == "forward" { return tw }
            if dir == "backward" { return !tw }
        }
        // Heurística de intersección
        let ahead = intersections.first(where: { $0 >= pass.s - 3 }).map { $0 - pass.s } ?? .infinity
        let behind = intersections.last(where: { $0 < pass.s - 3 }).map { pass.s - $0 } ?? .infinity
        if ahead > 45 { return false }
        if behind < 15 && behind < ahead { return false }
        return true
    }
}
