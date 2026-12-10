import SwiftUI
import MapKit

struct DriveView: View {
    @ObservedObject var session: PracticeSession
    let route: PracticeRoute
    let onClose: () -> Void
    @State private var camera: MapCameraPosition = .automatic
    @State private var confirmStop = false

    var body: some View {
        VStack(spacing: 0) {
            if session.state == .finished, let r = session.report {
                NavigationStack {
                    ResultsView(report: r)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar", action: onClose) } }
                }
            } else {
                header
                Map(position: $camera) {
                    MapPolyline(coordinates: route.points.map(\.coordinate)).stroke(.blue, lineWidth: 5)
                    if let c = session.current {
                        Annotation("", coordinate: c.coordinate) {
                            Circle().fill(.orange).frame(width: 18, height: 18).overlay(Circle().stroke(.white, lineWidth: 3))
                        }
                    }
                }
                .onChange(of: session.current) { _, new in
                    if let new { camera = .camera(MapCamera(centerCoordinate: new.coordinate, distance: 500)) }
                }
                feed
                Button { session.testAudio() } label: {
                    Label("Probar audio / repetir indicación", systemImage: "speaker.wave.2.fill").frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.bordered).padding(.horizontal)
                Button(role: .destructive) { confirmStop = true } label: {
                    Text("Terminar práctica").frame(maxWidth: .infinity).padding()
                }
                .buttonStyle(.borderedProminent).padding()
            }
        }
        .confirmationDialog("¿Terminar la práctica?", isPresented: $confirmStop) {
            Button("Terminar y ver resultados", role: .destructive) { session.finish() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.offRoute {
                Label("Fuera de ruta", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(.white).padding(8).frame(maxWidth: .infinity).background(.red)
            }
            Text(session.instruction).font(.title2.bold()).lineLimit(3).minimumScaleFactor(0.6)
            HStack {
                Text("\(Int(session.distanceToNext)) m").font(.title3.monospacedDigit())
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(Int(session.speedKmh.rounded())) km/h").font(.largeTitle.bold().monospacedDigit())
                    Text(session.limitKmh.map { "Límite OSM: \(Int($0))" } ?? "Límite: sin dato OSM").font(.caption)
                }
            }
            ProgressView(value: session.progress)
            HStack {
                Text("⏱ \(formatTime(session.elapsed))")
                Spacer()
                Text("GPS ±\(Int(session.accuracy)) m").foregroundStyle(session.accuracy > 20 ? .red : .secondary)
            }.font(.caption.monospacedDigit())
        }
        .padding()
    }

    private var feed: some View {
        List(Array(session.feed.prefix(6).enumerated()), id: \.offset) { Text($0.element).font(.footnote) }
            .listStyle(.plain)
            .frame(height: 150)
    }
}
