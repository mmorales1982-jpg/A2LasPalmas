import Foundation

// MARK: - Datos de rutas (routes.json, generado con OSRM sobre datos © OpenStreetMap)

struct LatLon: Codable, Hashable {
    var lat: Double
    var lon: Double
}

struct RouteFile: Codable {
    let source: String
    let routes: [PracticeRoute]
}

struct RouteStep: Codable, Hashable {
    let s: Double          // metros desde el inicio de la ruta
    let lat: Double
    let lon: Double
    let text: String
    let type: String
    let fast: Bool
}

struct PracticeRoute: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let distance: Double
    let durationMin: Double
    let coords: [[Double]]     // [lat, lon]
    let cum: [Double]          // distancia acumulada en cada vértice
    let steps: [RouteStep]
    let intersections: [Double] // distancia a lo largo de la ruta de cada intersección (OSRM)

    var points: [LatLon] { coords.map { LatLon(lat: $0[0], lon: $0[1]) } }

    static func == (a: PracticeRoute, b: PracticeRoute) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - Señales

enum SignKind: String, Codable, Hashable {
    case stop, giveWay
    var label: String { self == .stop ? "STOP" : "Ceda el paso" }
}

enum SignOrigin: String, Codable, Hashable { case osm, user }

struct TrafficSign: Codable, Identifiable, Hashable {
    var id: String              // "osm:<nodeId>" o "user:<uuid>"
    var kind: SignKind
    var lat: Double
    var lon: Double
    var origin: SignOrigin
    /// OSM: rumbo local (grados) de la vía que contiene el nodo, si se conoce.
    var wayBearings: [Double] = []
    /// OSM: valor de direction=forward/backward, si existe.
    var directionTag: String? = nil
    /// Señal añadida por el usuario: rumbo de circulación al que aplica (grados).
    var appliesBearing: Double? = nil
}

/// Una señal situada sobre una ruta concreta (s = metros desde el inicio).
struct RouteSign: Identifiable, Hashable {
    let sign: TrafficSign
    let s: Double
    let lateral: Double   // distancia perpendicular a la ruta (m)
    var id: String { sign.id + "@" + String(Int(s)) }
}

struct SpeedSegment: Codable, Hashable {
    let s0: Double
    let s1: Double
    let kmh: Double
}

// MARK: - Resultados

enum Verdict: String, Codable { case ok, warn, bad, unknown }

struct SignResult: Codable, Identifiable {
    var id = UUID()
    let signId: String
    let kind: SignKind
    let s: Double
    let lat: Double
    let lon: Double
    let verdict: Verdict
    let stops: Int
    let minSpeedKmh: Double
    let message: String
    let date: Date
}

struct SpeedEvent: Codable, Identifiable {
    var id = UUID()
    let s: Double
    let limit: Double
    let maxKmh: Double
    let seconds: Double
    let message: String
    let date: Date
}

struct TrackPoint: Codable {
    let t: Date
    let lat: Double
    let lon: Double
    let kmh: Double
    let acc: Double
}

struct SessionReport: Codable, Identifiable {
    var id = UUID()
    let routeId: String
    let routeName: String
    let start: Date
    var end: Date
    var distanceDone: Double
    var signResults: [SignResult]
    var speedEvents: [SpeedEvent]
    var offRouteCount: Int
    var simulated: Bool
    var track: [TrackPoint]
}
