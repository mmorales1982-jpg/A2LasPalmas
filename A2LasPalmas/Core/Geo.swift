import Foundation

enum Geo {
    static let earthR = 6_371_000.0

    static func distance(_ a: LatLon, _ b: LatLon) -> Double {
        let la1 = a.lat * .pi / 180, la2 = b.lat * .pi / 180
        let dLa = la2 - la1, dLo = (b.lon - a.lon) * .pi / 180
        let x = sin(dLa / 2) * sin(dLa / 2) + cos(la1) * cos(la2) * sin(dLo / 2) * sin(dLo / 2)
        return 2 * earthR * asin(min(1, sqrt(x)))
    }

    /// Rumbo inicial de a hacia b, en grados 0..360.
    static func bearing(_ a: LatLon, _ b: LatLon) -> Double {
        let la1 = a.lat * .pi / 180, la2 = b.lat * .pi / 180
        let dLo = (b.lon - a.lon) * .pi / 180
        let y = sin(dLo) * cos(la2)
        let x = cos(la1) * sin(la2) - sin(la1) * cos(la2) * cos(dLo)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Diferencia angular absoluta 0..180.
    static func angleDiff(_ a: Double, _ b: Double) -> Double {
        let d = abs((a - b).truncatingRemainder(dividingBy: 360))
        return d > 180 ? 360 - d : d
    }
}

/// Proyección local equirectangular (error despreciable en < 20 km).
struct LocalProjector {
    let lat0: Double
    let lon0: Double
    let kx: Double
    let ky: Double
    init(lat0: Double, lon0: Double) {
        self.lat0 = lat0; self.lon0 = lon0
        ky = 111_132.0
        kx = 111_320.0 * cos(lat0 * .pi / 180)
    }
    func xy(_ p: LatLon) -> (x: Double, y: Double) { ((p.lon - lon0) * kx, (p.lat - lat0) * ky) }
    func latLon(x: Double, y: Double) -> LatLon { LatLon(lat: lat0 + y / ky, lon: lon0 + x / kx) }
}

struct RouteProjection {
    let s: Double          // distancia a lo largo de la ruta
    let dist: Double       // distancia perpendicular
    let segment: Int
    let bearing: Double    // rumbo del tramo
}

/// Geometría de una ruta con búsqueda de proyección.
final class RouteGeometry {
    let route: PracticeRoute
    let proj: LocalProjector
    private let xs: [Double]
    private let ys: [Double]
    let cum: [Double]
    let total: Double
    private let pts: [LatLon]

    init(route: PracticeRoute) {
        self.route = route
        pts = route.points
        let first = pts.first ?? LatLon(lat: 28.1, lon: -15.45)
        proj = LocalProjector(lat0: first.lat, lon0: first.lon)
        var xs: [Double] = [], ys: [Double] = []
        for p in pts { let v = proj.xy(p); xs.append(v.x); ys.append(v.y) }
        self.xs = xs; self.ys = ys
        // distancia acumulada recalculada en el plano local, coherente con la proyección
        var c: [Double] = [0]
        for i in 1..<max(1, pts.count) { c.append(c[i - 1] + hypot(xs[i] - xs[i - 1], ys[i] - ys[i - 1])) }
        cum = c
        total = c.last ?? 0
    }

    var segmentCount: Int { max(0, pts.count - 1) }

    func segmentBearing(_ i: Int) -> Double {
        let dx = xs[i + 1] - xs[i], dy = ys[i + 1] - ys[i]
        let deg = atan2(dx, dy) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Índice del primer vértice con cum >= s.
    private func lowerBound(_ s: Double) -> Int {
        var lo = 0, hi = cum.count
        while lo < hi { let m = (lo + hi) / 2; if cum[m] < s { lo = m + 1 } else { hi = m } }
        return lo
    }

    func projectOnSegment(_ i: Int, x: Double, y: Double) -> RouteProjection {
        let ax = xs[i], ay = ys[i], bx = xs[i + 1], by = ys[i + 1]
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        var t = len2 > 0 ? ((x - ax) * dx + (y - ay) * dy) / len2 : 0
        t = min(1, max(0, t))
        let px = ax + t * dx, py = ay + t * dy
        let d = hypot(x - px, y - py)
        return RouteProjection(s: cum[i] + t * (cum[i + 1] - cum[i]), dist: d, segment: i, bearing: segmentBearing(i))
    }

    /// Mejor proyección en la ventana [sMin, sMax] (o en toda la ruta).
    func project(_ p: LatLon, sMin: Double = -.infinity, sMax: Double = .infinity, heading: Double? = nil, maxHeadingDiff: Double = 75) -> RouteProjection? {
        guard segmentCount > 0 else { return nil }
        let v = proj.xy(p)
        let i0 = sMin.isFinite ? max(0, lowerBound(sMin) - 1) : 0
        let i1 = sMax.isFinite ? min(segmentCount - 1, lowerBound(sMax)) : segmentCount - 1
        if i0 > i1 { return nil }
        var best: RouteProjection?
        for i in i0...i1 {
            let r = projectOnSegment(i, x: v.x, y: v.y)
            if let h = heading, Geo.angleDiff(h, r.bearing) > maxHeadingDiff { continue }
            if best == nil || r.dist < best!.dist { best = r }
        }
        return best
    }

    /// Todos los pasos de la ruta cerca de un punto (la ruta puede pasar varias veces).
    func passes(near p: LatLon, maxDist: Double, minSeparation: Double = 60) -> [RouteProjection] {
        guard segmentCount > 0 else { return [] }
        let v = proj.xy(p)
        var cands: [RouteProjection] = []
        for i in 0..<segmentCount {
            let r = projectOnSegment(i, x: v.x, y: v.y)
            if r.dist <= maxDist { cands.append(r) }
        }
        cands.sort { $0.s < $1.s }
        var groups: [RouteProjection] = []
        for c in cands {
            if let last = groups.last, c.s - last.s < minSeparation {
                if c.dist < last.dist { groups[groups.count - 1] = c }
            } else { groups.append(c) }
        }
        return groups
    }

    func point(at s: Double) -> LatLon {
        guard segmentCount > 0 else { return route.points.first ?? LatLon(lat: 0, lon: 0) }
        let sc = min(max(0, s), total)
        var i = max(0, lowerBound(sc) - 1)
        if i >= segmentCount { i = segmentCount - 1 }
        let seg = cum[i + 1] - cum[i]
        let t = seg > 0 ? (sc - cum[i]) / seg : 0
        return proj.latLon(x: xs[i] + t * (xs[i + 1] - xs[i]), y: ys[i] + t * (ys[i + 1] - ys[i]))
    }

    func bearing(at s: Double) -> Double {
        guard segmentCount > 0 else { return 0 }
        var i = max(0, lowerBound(min(max(0, s), total)) - 1)
        if i >= segmentCount { i = segmentCount - 1 }
        return segmentBearing(i)
    }
}
