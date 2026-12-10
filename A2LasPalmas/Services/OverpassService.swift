import Foundation

/// Descarga desde OpenStreetMap (API Overpass) las señales STOP / Ceda el paso
/// y los límites de velocidad (maxspeed) en el área de la ruta.
/// Datos © OpenStreetMap contributors, licencia ODbL.
struct OSMData {
    var signs: [TrafficSign]
    var speedSegments: [SpeedSegment]
    var fetchedAt: Date
    var fromCache: Bool
}

enum OverpassError: LocalizedError {
    case http(Int), noData
    var errorDescription: String? {
        switch self {
        case .http(let c): return "Overpass respondió con error \(c). Inténtalo en unos minutos."
        case .noData: return "No hay datos de OpenStreetMap descargados para esta ruta."
        }
    }
}

final class OverpassService {
    static let shared = OverpassService()
    private let endpoint = URL(string: "https://overpass-api.de/api/interpreter")!

    private func cacheURL(_ routeId: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("overpass_\(routeId).json")
    }

    func query(for route: PracticeRoute) -> String {
        let lats = route.coords.map { $0[0] }, lons = route.coords.map { $0[1] }
        let pad = 0.002
        let bbox = String(format: "%.5f,%.5f,%.5f,%.5f",
                          (lats.min() ?? 0) - pad, (lons.min() ?? 0) - pad,
                          (lats.max() ?? 0) + pad, (lons.max() ?? 0) + pad)
        return """
        [out:json][timeout:90];
        (
          node["highway"~"^(stop|give_way)$"](\(bbox));
          node["traffic_sign"~"ES:R[12]"](\(bbox));
        )->.signs;
        .signs out body;
        way(bn.signs)["highway"];
        out body geom;
        way["highway"]["maxspeed"](\(bbox));
        out body geom;
        """
    }

    /// Descarga (o usa la caché si `forceRefresh` es false y existe).
    func load(route: PracticeRoute, geo: RouteGeometry, forceRefresh: Bool) async throws -> OSMData {
        let url = cacheURL(route.id)
        if !forceRefresh, let data = try? Data(contentsOf: url) {
            let date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? Date()
            return try parse(data, geo: geo, fetchedAt: date, fromCache: true)
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = "data=" + (query(for: route).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        req.httpBody = body.data(using: .utf8)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw OverpassError.http(h.statusCode) }
            let parsed = try parse(data, geo: geo, fetchedAt: Date(), fromCache: false)
            try? data.write(to: url)
            return parsed
        } catch {
            // Sin red o Overpass saturado: usar la caché si existe.
            if let data = try? Data(contentsOf: url) {
                return try parse(data, geo: geo, fetchedAt: Date.distantPast, fromCache: true)
            }
            throw error
        }
    }

    // MARK: - Parseo

    private struct Resp: Decodable { let elements: [El] }
    private struct El: Decodable {
        let type: String
        let id: Int64
        let lat: Double?
        let lon: Double?
        let tags: [String: String]?
        let nodes: [Int64]?
        let geometry: [Pt]?
    }
    private struct Pt: Decodable { let lat: Double; let lon: Double }

    private static func signKind(_ tags: [String: String]) -> SignKind? {
        if tags["highway"] == "stop" { return .stop }
        if tags["highway"] == "give_way" { return .giveWay }
        if let ts = tags["traffic_sign"] {
            let tokens = ts.split(whereSeparator: { $0 == ";" || $0 == "," }).map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
            if tokens.contains(where: { $0 == "ES:R2" || $0.hasPrefix("ES:R2[") }) { return .stop }
            if tokens.contains(where: { $0 == "ES:R1" || $0.hasPrefix("ES:R1[") }) { return .giveWay }
        }
        return nil
    }

    static func parseMaxspeed(_ v: String) -> Double? {
        let t = v.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = t.prefix(while: { $0.isNumber || $0 == "." })
        guard let n = Double(digits), n > 0 else { return nil }   // "ES:urban", "none", etc. → sin dato
        return t.contains("mph") ? n * 1.609 : n
    }

    func parse(_ data: Data, geo: RouteGeometry, fetchedAt: Date, fromCache: Bool) throws -> OSMData {
        let resp = try JSONDecoder().decode(Resp.self, from: data)
        let nodes = resp.elements.filter { $0.type == "node" }
        let ways = resp.elements.filter { $0.type == "way" }

        // Señales
        var signs: [TrafficSign] = []
        for n in nodes {
            guard let lat = n.lat, let lon = n.lon, let tags = n.tags, let kind = Self.signKind(tags) else { continue }
            var bearings: [Double] = []
            for w in ways {
                guard let ids = w.nodes, let g = w.geometry, g.count == ids.count, g.count >= 2,
                      w.tags?["highway"] != nil, let k = ids.firstIndex(of: n.id) else { continue }
                let a = g[max(0, k - 1)], b = g[min(g.count - 1, k + 1)]
                bearings.append(Geo.bearing(LatLon(lat: a.lat, lon: a.lon), LatLon(lat: b.lat, lon: b.lon)))
            }
            let dir = tags["direction"].flatMap { ["forward", "backward"].contains($0.lowercased()) ? $0 : nil }
            signs.append(TrafficSign(id: "osm:\(n.id)", kind: kind, lat: lat, lon: lon, origin: .osm,
                                     wayBearings: bearings, directionTag: dir))
        }

        // Límites de velocidad: asignar a cada tramo de la ruta el maxspeed de la vía OSM coincidente.
        struct WSeg { let ax, ay, bx, by, kmh, bearing: Double }
        var wsegs: [WSeg] = []
        for w in ways {
            guard let ms = w.tags?["maxspeed"], let kmh = Self.parseMaxspeed(ms), let g = w.geometry, g.count >= 2 else { continue }
            for i in 0..<(g.count - 1) {
                let a = geo.proj.xy(LatLon(lat: g[i].lat, lon: g[i].lon))
                let b = geo.proj.xy(LatLon(lat: g[i + 1].lat, lon: g[i + 1].lon))
                let br = (atan2(b.x - a.x, b.y - a.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                wsegs.append(WSeg(ax: a.x, ay: a.y, bx: b.x, by: b.y, kmh: kmh, bearing: br))
            }
        }
        var perSeg: [(s0: Double, s1: Double, kmh: Double?)] = []
        let pts = geo.route.points
        for i in 0..<geo.segmentCount {
            let a = geo.proj.xy(pts[i]), b = geo.proj.xy(pts[i + 1])
            let mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2
            let rb = geo.segmentBearing(i)
            var best: (d: Double, kmh: Double)?
            for w in wsegs {
                if mx < min(w.ax, w.bx) - 10 || mx > max(w.ax, w.bx) + 10 || my < min(w.ay, w.by) - 10 || my > max(w.ay, w.by) + 10 { continue }
                let ad = Geo.angleDiff(rb, w.bearing)
                if ad > 25 && ad < 155 { continue }
                let dx = w.bx - w.ax, dy = w.by - w.ay, l2 = dx * dx + dy * dy
                let t = l2 > 0 ? min(1, max(0, ((mx - w.ax) * dx + (my - w.ay) * dy) / l2)) : 0
                let d = hypot(mx - (w.ax + t * dx), my - (w.ay + t * dy))
                if d <= 8, best == nil || d < best!.d { best = (d, w.kmh) }
            }
            perSeg.append((geo.cum[i], geo.cum[i + 1], best?.kmh))
        }
        var speed: [SpeedSegment] = []
        for p in perSeg {
            guard let k = p.kmh else { continue }
            if let last = speed.last, last.kmh == k, abs(last.s1 - p.s0) < 1 {
                speed[speed.count - 1] = SpeedSegment(s0: last.s0, s1: p.s1, kmh: k)
            } else {
                speed.append(SpeedSegment(s0: p.s0, s1: p.s1, kmh: k))
            }
        }
        return OSMData(signs: signs, speedSegments: speed, fetchedAt: fetchedAt, fromCache: fromCache)
    }
}
