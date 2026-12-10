import Foundation

@MainActor
final class RouteStore: ObservableObject {
    @Published private(set) var routes: [PracticeRoute] = []
    @Published private(set) var source: String = ""
    init() {
        guard let url = Bundle.main.url(forResource: "routes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(RouteFile.self, from: data) else { return }
        routes = file.routes
        source = file.source
    }
}

@MainActor
final class ReportStore: ObservableObject {
    @Published private(set) var reports: [SessionReport] = []

    private var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("informes")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() { reload() }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        reports = files.compactMap { try? dec.decode(SessionReport.self, from: Data(contentsOf: $0)) }
            .sorted { $0.start > $1.start }
    }

    func save(_ r: SessionReport) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(r) { try? d.write(to: dir.appendingPathComponent("\(r.id.uuidString).json"), options: .atomic) }
        reload()
    }

    func delete(_ r: SessionReport) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(r.id.uuidString).json"))
        reload()
    }

    /// Exporta la traza como GPX (para verla en otras apps o enseñarla al profesor).
    func gpxURL(for r: SessionReport) -> URL {
        let f = ISO8601DateFormatter()
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"A2 Las Palmas\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        for sr in r.signResults {
            s += "<wpt lat=\"\(sr.lat)\" lon=\"\(sr.lon)\"><name>\(sr.kind.label) \(sr.verdict.rawValue)</name><desc>\(xml(sr.message))</desc></wpt>\n"
        }
        s += "<trk><name>\(xml(r.routeName))</name><trkseg>\n"
        for p in r.track { s += "<trkpt lat=\"\(p.lat)\" lon=\"\(p.lon)\"><time>\(f.string(from: p.t))</time></trkpt>\n" }
        s += "</trkseg></trk></gpx>\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("practica_\(r.routeId).gpx")
        try? s.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func xml(_ t: String) -> String {
        t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
