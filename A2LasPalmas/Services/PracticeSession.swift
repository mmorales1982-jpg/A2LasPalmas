import Foundation
import CoreLocation

/// Orquesta una práctica: GPS → seguimiento de ruta → indicaciones de voz → evaluación de señales.
/// Todo el procesamiento ocurre al recibir cada posición, por lo que sigue funcionando
/// con el iPhone bloqueado (no depende de temporizadores de pantalla).
@MainActor
final class PracticeSession: ObservableObject {
    enum State { case idle, running, finished }

    @Published var state: State = .idle
    @Published var instruction: String = ""
    @Published var distanceToNext: Double = 0
    @Published var speedKmh: Double = 0
    @Published var limitKmh: Double?
    @Published var offRoute = false
    @Published var progress: Double = 0
    @Published var elapsed: TimeInterval = 0
    @Published var accuracy: Double = 0
    @Published var current: LatLon?
    @Published var feed: [String] = []
    @Published var report: SessionReport?

    let location = LocationService()
    private let voice = Voice.shared
    private var simulator: Simulator?

    private var geo: RouteGeometry!
    private var tracker: RouteTracker!
    private var announcer: Announcer!
    private var evaluator: SignEvaluator!
    private var speed: SpeedChecker!
    private var lastFix: (p: LatLon, t: Date)?
    private var startDate = Date()
    private var announced25 = false
    private var routeSigns: [RouteSign] = []

    struct Options {
        var preWarnSigns = true
        var simulate = false
        var simSpeedFactor = 1.0
    }

    func start(route: PracticeRoute, geo: RouteGeometry, signs: [RouteSign], speedSegments: [SpeedSegment], options: Options) {
        self.geo = geo
        tracker = RouteTracker(geo: geo)
        announcer = Announcer(steps: route.steps)
        var cfg = SignEvaluator.Config(); cfg.preWarn = options.preWarnSigns
        evaluator = SignEvaluator(signs: signs, config: cfg)
        speed = SpeedChecker(segments: speedSegments)
        routeSigns = signs
        startDate = Date(); announced25 = false; lastFix = nil
        feed = []; offRoute = false; progress = 0
        report = SessionReport(routeId: route.id, routeName: route.name, start: startDate, end: startDate,
                               distanceDone: 0, signResults: [], speedEvents: [], offRouteCount: 0,
                               simulated: options.simulate, track: [])
        state = .running
        voice.configureSession()
        voice.say("Empezamos la práctica. \(route.name). Señales en la ruta: \(signs.filter { $0.sign.kind == .stop }.count) STOP y \(signs.filter { $0.sign.kind == .giveWay }.count) ceda el paso. " + (announcer.firstText ?? ""))
        instruction = announcer.firstText ?? ""

        if options.simulate {
            let sim = Simulator(speedFactor: options.simSpeedFactor)
            simulator = sim
            sim.start(geo: geo, signs: signs) { [weak self] p, kmh, heading, t in
                self?.process(p: p, kmh: kmh, heading: heading, accuracy: 5, time: t)
            }
        } else {
            location.onLocation = { [weak self] loc in self?.handle(loc) }
            location.start()
        }
    }

    private func handle(_ loc: CLLocation) {
        guard state == .running, loc.horizontalAccuracy >= 0 else { return }
        let p = LatLon(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        var kmh: Double
        if loc.speed >= 0 {
            kmh = loc.speed * 3.6
        } else if let last = lastFix {
            let dt = loc.timestamp.timeIntervalSince(last.t)
            kmh = dt > 0 ? Geo.distance(last.p, p) / dt * 3.6 : 0
        } else { kmh = 0 }
        let heading: Double? = (loc.course >= 0 && kmh > 8) ? loc.course : nil
        process(p: p, kmh: kmh, heading: heading, accuracy: loc.horizontalAccuracy, time: loc.timestamp)
    }

    private func process(p: LatLon, kmh: Double, heading: Double?, accuracy acc: Double, time: Date) {
        guard state == .running else { return }
        lastFix = (p, time)
        current = p; speedKmh = kmh; accuracy = acc
        elapsed = time.timeIntervalSince(startDate)
        report?.track.append(TrackPoint(t: time, lat: p.lat, lon: p.lon, kmh: kmh, acc: acc))

        switch tracker.update(p, accuracy: acc, heading: heading, speedMS: kmh / 3.6, time: time) {
        case .wentOffRoute:
            offRoute = true; report?.offRouteCount += 1
            say("Te has salido de la ruta. Vuelve al recorrido cuando sea seguro.", important: true)
        case .backOnRoute:
            offRoute = false
            say("De nuevo en la ruta.")
        case .none: break
        }
        guard tracker.located else { instruction = "Dirígete al inicio de la ruta"; return }

        let s = tracker.s
        progress = geo.total > 0 ? s / geo.total : 0
        report?.distanceDone = s

        if !offRoute, let text = announcer.update(s: s, speedMS: kmh / 3.6) { say(text) }
        if let next = announcer.nextStep(after: s) {
            instruction = next.step.text
            distanceToNext = max(0, next.step.s - s)
        }

        for ev in evaluator.update(s: s, kmh: kmh, time: time, onRoute: !offRoute) {
            switch ev {
            case .preWarning(let t): say(t)
            case .result(let r):
                report?.signResults.append(r)
                feed.insert(r.message, at: 0)
                say(r.message, important: r.verdict == .bad)
            }
        }

        limitKmh = speed.limit(at: s)
        if let e = speed.update(s: s, kmh: kmh, time: time) {
            report?.speedEvents.append(e)
            feed.insert(e.message, at: 0)
            say(e.message, important: true)
        }

        if !announced25 && elapsed >= 25 * 60 {
            announced25 = true
            say("Han pasado veinticinco minutos de práctica.")
        }
        if tracker.finished { finish(spoken: true) }
    }

    private func say(_ t: String, important: Bool = false) { voice.say(t, interrupt: important) }

    func finish(spoken: Bool = false) {
        guard state == .running else { return }
        simulator?.stop(); simulator = nil
        location.stop(); location.onLocation = nil
        report?.end = lastFix?.t ?? Date()
        state = .finished
        if let r = report {
            let bad = r.signResults.filter { $0.verdict == .bad }.count
            let ok = r.signResults.filter { $0.verdict == .ok }.count
            voice.say("Práctica terminada. Señales correctas: \(ok). Con error: \(bad). Excesos de velocidad: \(r.speedEvents.count). Salidas de ruta: \(r.offRouteCount).")
        }
    }

    /// Botón "Probar audio": confirma que la voz llega al intercomunicador y repite la indicación.
    func testAudio() {
        var t = "Prueba de audio."
        if state == .running, tracker?.located == true, let next = announcer?.nextStep(after: tracker.s) {
            t += " En \(Int(max(0, next.step.s - tracker.s) / 10) * 10) metros, " + next.step.text
        } else if state == .running {
            t += " Dirígete al inicio de la ruta."
        } else {
            t += " Si me oyes por el intercomunicador del casco, el sonido está bien configurado."
        }
        voice.configureSession()
        voice.say(t, interrupt: true)
    }

    func reset() { state = .idle; report = nil }
}
