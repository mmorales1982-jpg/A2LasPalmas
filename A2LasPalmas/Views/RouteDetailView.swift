import SwiftUI
import MapKit
import UniformTypeIdentifiers

struct RouteDetailView: View {
    let route: PracticeRoute
    @EnvironmentObject var signStore: SignStore
    @EnvironmentObject var reports: ReportStore
    @StateObject private var session = PracticeSession()

    @AppStorage("preWarnSigns") private var preWarnSigns = true
    @AppStorage("simSpeedFactor") private var simSpeedFactor = 4.0

    @State private var geo: RouteGeometry?
    @State private var osm: OSMData?
    @State private var loading = false
    @State private var errorText: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var addMode = false
    @State private var pendingPoint: LatLon?
    @State private var showDrive = false
    @State private var importing = false

    private var allSigns: [TrafficSign] { (osm?.signs ?? []) + signStore.userSigns }
    private var routeSigns: [RouteSign] {
        guard let geo else { return [] }
        return SignMatcher.match(signs: allSigns, hidden: signStore.hidden, geo: geo)
    }
    /// Señales cercanas a la ruta que se descartaron u ocultaron (para revisarlas).
    private var nearbyOthers: [TrafficSign] {
        guard let geo else { return [] }
        let used = Set(routeSigns.map(\.sign.id))
        return allSigns.filter { !used.contains($0.id) && !geo.passes(near: LatLon(lat: $0.lat, lon: $0.lon), maxDist: 25).isEmpty }
    }

    var body: some View {
        List {
            Section {
                MapReader { proxy in
                    Map(position: $camera) {
                        MapPolyline(coordinates: route.points.map(\.coordinate)).stroke(.blue, lineWidth: 4)
                        if let first = route.points.first {
                            Annotation("Salida", coordinate: first.coordinate) {
                                Image(systemName: "flag.checkered").padding(4).background(.white, in: Circle())
                            }
                        }
                        ForEach(routeSigns) { rs in
                            Annotation("", coordinate: LatLon(lat: rs.sign.lat, lon: rs.sign.lon).coordinate) { SignBadge(kind: rs.sign.kind) }
                        }
                        ForEach(nearbyOthers) { s in
                            Annotation("", coordinate: LatLon(lat: s.lat, lon: s.lon).coordinate) { SignBadge(kind: s.kind, dimmed: true) }
                        }
                        UserAnnotation()
                    }
                    .onTapGesture { pt in
                        guard addMode, let c = proxy.convert(pt, from: .local) else { return }
                        pendingPoint = LatLon(lat: c.latitude, lon: c.longitude)
                    }
                }
                .frame(height: 360)
                .listRowInsets(EdgeInsets())

                Toggle(isOn: $addMode) { Label("Añadir señal tocando el mapa", systemImage: "hand.tap") }
            } footer: {
                Text("Rojo = señal que se evaluará en esta ruta. Atenuada = señal cercana descartada (de otra calle o sentido) u ocultada.")
            }

            Section("Señales en la ruta") {
                if loading { ProgressView("Descargando señales y límites de OpenStreetMap…") }
                if let e = errorText { Text(e).foregroundStyle(.red).font(.footnote) }
                if let o = osm {
                    Text("OSM: \(o.signs.count) señales en la zona · \(o.speedSegments.count) tramos con límite de velocidad · \(o.fromCache ? "desde caché" : "descargado ahora")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                let stops = routeSigns.filter { $0.sign.kind == .stop }.count
                let gw = routeSigns.filter { $0.sign.kind == .giveWay }.count
                Text("\(stops) STOP · \(gw) Ceda el paso").font(.headline)
                ForEach(routeSigns) { rs in
                    HStack {
                        SignBadge(kind: rs.sign.kind)
                        VStack(alignment: .leading) {
                            Text("\(rs.sign.kind.label) a \(String(format: "%.1f", rs.s / 1000)) km")
                            Text(rs.sign.origin == .user ? "Añadida por ti" : "OpenStreetMap \(rs.sign.id)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .onTapGesture { camera = .camera(MapCamera(centerCoordinate: LatLon(lat: rs.sign.lat, lon: rs.sign.lon).coordinate, distance: 400)) }
                    .swipeActions {
                        if rs.sign.origin == .user {
                            Button("Borrar", role: .destructive) { signStore.remove(rs.sign.id) }
                        } else {
                            Button("Ocultar") { signStore.toggleHidden(rs.sign.id) }.tint(.orange)
                        }
                    }
                }
                if !signStore.hidden.isEmpty {
                    DisclosureGroup("Ocultadas (\(signStore.hidden.count))") {
                        ForEach(Array(signStore.hidden).sorted(), id: \.self) { id in
                            HStack { Text(id).font(.caption); Spacer(); Button("Restaurar") { signStore.toggleHidden(id) } }
                        }
                    }
                }
                Button { Task { await loadOSM(force: true) } } label: { Label("Actualizar desde OpenStreetMap", systemImage: "arrow.clockwise") }
                ShareLink(item: SignStore.fileURL) { Label("Exportar mis señales", systemImage: "square.and.arrow.up") }
                Button { importing = true } label: { Label("Importar señales", systemImage: "square.and.arrow.down") }
            }

            Section("Practicar") {
                Toggle("Avisar de las señales antes de llegar", isOn: $preWarnSigns)
                Button { session.testAudio() } label: { Label("Probar audio (intercomunicador)", systemImage: "speaker.wave.2.fill") }
                Button {
                    startPractice(simulate: false)
                } label: { Label("Empezar práctica con GPS", systemImage: "play.circle.fill").font(.headline) }
                .disabled(geo == nil)
                HStack {
                    Button { startPractice(simulate: true) } label: { Label("Simular ruta", systemImage: "play.rectangle") }
                    Spacer()
                    Picker("Velocidad", selection: $simSpeedFactor) {
                        Text("x1").tag(1.0); Text("x4").tag(4.0); Text("x10").tag(10.0)
                    }.pickerStyle(.segmented).frame(width: 150)
                }
                .disabled(geo == nil)
            }
        }
        .navigationTitle(route.id)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if geo == nil { geo = RouteGeometry(route: route) }
            if osm == nil { await loadOSM(force: false) }
            session.location.requestPermission()
        }
        .confirmationDialog("¿Qué señal hay aquí?", isPresented: Binding(get: { pendingPoint != nil }, set: { if !$0 { pendingPoint = nil } })) {
            Button("STOP") { addSign(.stop) }
            Button("Ceda el paso") { addSign(.giveWay) }
            Button("Cancelar", role: .cancel) { pendingPoint = nil }
        } message: { Text("Se aplicará en el sentido de circulación de la ruta en ese punto.") }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do { try signStore.importFile(url) } catch { errorText = "No se pudo importar: \(error.localizedDescription)" }
            }
        }
        .fullScreenCover(isPresented: $showDrive) {
            DriveView(session: session, route: route) { showDrive = false; session.reset() }
                .environmentObject(reports)
        }
        .onChange(of: session.state) { _, new in
            if new == .finished, let r = session.report { reports.save(r) }
        }
    }

    private func loadOSM(force: Bool) async {
        guard let geo else { return }
        loading = true; errorText = nil
        do { osm = try await OverpassService.shared.load(route: route, geo: geo, forceRefresh: force) }
        catch { errorText = "No se pudieron descargar las señales de OpenStreetMap: \(error.localizedDescription). Puedes añadirlas a mano." }
        loading = false
    }

    private func addSign(_ kind: SignKind) {
        guard let p = pendingPoint else { return }
        var bearing: Double?
        if let geo, let pass = geo.project(p), pass.dist <= 30 { bearing = pass.bearing }
        signStore.add(kind: kind, at: p, bearing: bearing)
        pendingPoint = nil
    }

    private func startPractice(simulate: Bool) {
        guard let geo else { return }
        var opt = PracticeSession.Options()
        opt.preWarnSigns = preWarnSigns
        opt.simulate = simulate
        opt.simSpeedFactor = simSpeedFactor
        session.start(route: route, geo: geo, signs: routeSigns, speedSegments: osm?.speedSegments ?? [], options: opt)
        showDrive = true
    }
}
