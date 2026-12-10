import Foundation

/// Evalúa STOP y Ceda el paso a partir de la velocidad GPS en la zona de aproximación.
///
/// LIMITACIONES: el GPS del iPhone tiene un error de posición típico de 5–15 m y la
/// velocidad GPS se actualiza ~1 vez/s. La app puede saber si la moto se detuvo
/// (velocidad ≈ 0 durante ≥ 1 s) y cuántas veces, pero NO si la rueda quedó exactamente
/// en la línea de detención, ni si había tráfico al que ceder.
final class SignEvaluator {
    struct Config {
        var zoneBefore: Double = 40      // m antes de la señal donde empieza a analizar
        var zoneAfter: Double = 20       // m después de la señal donde cierra el análisis
        var stopSpeedKmh: Double = 1.5   // por debajo = parado
        var stopMinSeconds: Double = 1.0 // tiempo mínimo para contar una detención
        var moveAgainKmh: Double = 2.5   // a partir de aquí = ha vuelto a moverse (avance lento entre dos paradas)
        var giveWayOkKmh: Double = 15
        var giveWayWarnKmh: Double = 25
        var preWarn: Bool = true
    }

    private struct Track {
        let rs: RouteSign
        var active = false
        var done = false
        var warned = false
        var stops = 0
        var stoppedSince: Date?
        var counted = false
        var minKmh = Double.infinity
        var firstStopS: Double?
    }

    enum Event {
        case preWarning(String)
        case result(SignResult)
    }

    private var tracks: [Track]
    var config: Config

    init(signs: [RouteSign], config: Config = Config()) {
        self.config = config
        tracks = signs.sorted { $0.s < $1.s }.map { Track(rs: $0) }
    }

    var pendingCount: Int { tracks.filter { !$0.done }.count }

    func update(s: Double, kmh: Double, time: Date, onRoute: Bool) -> [Event] {
        var events: [Event] = []
        for i in tracks.indices where !tracks[i].done {
            let d = tracks[i].rs.s - s     // >0: la señal está delante
            if d > 600 { break }           // ordenadas por s

            if config.preWarn && !tracks[i].warned && d > 20 && d <= max(70, kmh / 3.6 * 8) {
                tracks[i].warned = true
                events.append(.preWarning("Atención, \(tracks[i].rs.sign.kind.label) en \(Int((d / 10).rounded()) * 10) metros."))
            }

            if d <= config.zoneBefore && d >= -config.zoneAfter && onRoute {
                tracks[i].active = true
                tracks[i].minKmh = min(tracks[i].minKmh, kmh)
                if kmh < config.stopSpeedKmh {
                    if tracks[i].stoppedSince == nil { tracks[i].stoppedSince = time }
                    if !tracks[i].counted, let since = tracks[i].stoppedSince,
                       time.timeIntervalSince(since) >= config.stopMinSeconds {
                        tracks[i].stops += 1
                        tracks[i].counted = true
                        if tracks[i].firstStopS == nil { tracks[i].firstStopS = s }
                    }
                } else {
                    tracks[i].stoppedSince = nil
                    if kmh >= config.moveAgainKmh { tracks[i].counted = false }
                }
            }

            if d < -config.zoneAfter {
                tracks[i].done = true
                if tracks[i].active { events.append(.result(evaluate(tracks[i], time: time))) }
            }
        }
        return events
    }

    private func evaluate(_ t: Track, time: Date) -> SignResult {
        let minK = t.minKmh.isFinite ? t.minKmh : -1
        let minTxt = minK >= 0 ? "\(Int(minK.rounded())) km/h" : "sin dato"
        var verdict: Verdict
        var msg: String
        switch t.rs.sign.kind {
        case .stop:
            if t.stops == 0 {
                verdict = .bad
                msg = "STOP no respetado. No has detenido la moto por completo. Velocidad mínima \(minTxt)."
            } else if t.stops == 1 {
                verdict = .ok
                msg = "STOP correcto. Una detención."
            } else {
                verdict = .ok
                msg = "STOP correcto. \(t.stops) detenciones. Si la segunda fue para ganar visibilidad, bien hecho."
            }
            if let fs = t.firstStopS, t.rs.s - fs > 20 {
                msg += " Te detuviste unos \(Int(t.rs.s - fs)) metros antes de la señal: acércate más a la línea."
                if verdict == .ok { verdict = .warn }
            }
        case .giveWay:
            if t.stops > 0 || minK <= config.giveWayOkKmh {
                verdict = .ok
                msg = t.stops > 0 ? "Ceda el paso correcto. Te detuviste." : "Ceda el paso correcto. Redujiste a \(minTxt)."
            } else if minK <= config.giveWayWarnKmh {
                verdict = .warn
                msg = "Ceda el paso mejorable. Pasaste a \(minTxt). Reduce más para poder mirar y ceder."
            } else {
                verdict = .bad
                msg = "Ceda el paso mal. No has reducido: \(minTxt)."
            }
        }
        return SignResult(signId: t.rs.sign.id, kind: t.rs.sign.kind, s: t.rs.s,
                          lat: t.rs.sign.lat, lon: t.rs.sign.lon, verdict: verdict,
                          stops: t.stops, minSpeedKmh: minK, message: msg, date: time)
    }
}
