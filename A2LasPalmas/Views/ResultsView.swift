import SwiftUI
import MapKit

struct ResultsView: View {
    let report: SessionReport
    @EnvironmentObject var reports: ReportStore

    var body: some View {
        List {
            Section {
                Map {
                    MapPolyline(coordinates: report.track.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }).stroke(.purple, lineWidth: 4)
                    ForEach(report.signResults) { r in
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: r.lat, longitude: r.lon)) {
                            Image(systemName: r.verdict.icon).foregroundStyle(r.verdict.color).background(.white, in: Circle())
                        }
                    }
                }
                .frame(height: 260)
                .listRowInsets(EdgeInsets())
            }
            Section("Resumen") {
                LabeledContent("Duración", value: formatTime(report.end.timeIntervalSince(report.start)))
                LabeledContent("Distancia en ruta", value: String(format: "%.1f km", report.distanceDone / 1000))
                LabeledContent("Señales correctas", value: "\(report.signResults.filter { $0.verdict == .ok }.count)")
                LabeledContent("Mejorables", value: "\(report.signResults.filter { $0.verdict == .warn }.count)")
                LabeledContent("Con error", value: "\(report.signResults.filter { $0.verdict == .bad }.count)")
                LabeledContent("Excesos de velocidad", value: "\(report.speedEvents.count)")
                LabeledContent("Salidas de ruta", value: "\(report.offRouteCount)")
                if report.simulated { Text("Práctica simulada").foregroundStyle(.secondary) }
            }
            Section("Señales") {
                ForEach(report.signResults) { r in
                    HStack(alignment: .top) {
                        Image(systemName: r.verdict.icon).foregroundStyle(r.verdict.color)
                        VStack(alignment: .leading) {
                            Text(r.message)
                            Text("km \(String(format: "%.2f", r.s / 1000)) · detenciones: \(r.stops) · mínima: \(Int(r.minSpeedKmh.rounded())) km/h")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !report.speedEvents.isEmpty {
                Section("Velocidad") { ForEach(report.speedEvents) { Text($0.message) } }
            }
            Section {
                ShareLink(item: reports.gpxURL(for: report)) { Label("Exportar traza GPX", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Evaluación orientativa basada en GPS. No sustituye la valoración de tu profesor ni del examinador.")
            }
        }
        .navigationTitle("Resultados")
    }
}
