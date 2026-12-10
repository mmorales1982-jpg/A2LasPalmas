import SwiftUI

struct HomeView: View {
    @EnvironmentObject var routes: RouteStore
    @EnvironmentObject var reports: ReportStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(routes.routes) { r in
                        NavigationLink(value: r) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(r.name).font(.headline)
                                Text(String(format: "%.1f km · ≈ %.0f min (estimación OSRM)", r.distance / 1000, r.durationMin))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Rutas de práctica A2 · Las Palmas de G.C.") } footer: { Text(routes.source).font(.caption2) }

                Section("Historial") {
                    if reports.reports.isEmpty { Text("Aún no hay prácticas guardadas").foregroundStyle(.secondary) }
                    ForEach(reports.reports) { r in
                        NavigationLink {
                            ResultsView(report: r)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(r.routeName).lineLimit(1)
                                Text("\(r.start.formatted(date: .abbreviated, time: .shortened))\(r.simulated ? " · simulada" : "") · ✅ \(r.signResults.filter { $0.verdict == .ok }.count)  ❌ \(r.signResults.filter { $0.verdict == .bad }.count)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Borrar", role: .destructive) { reports.delete(r) } }
                    }
                }

                Section("Cómo funciona y límites") {
                    Text("• Las indicaciones se dicen por voz y salen por el intercomunicador del casco. Funciona con el iPhone bloqueado: verás el indicador azul de ubicación.")
                    Text("• STOP: la app cuenta cuántas veces la moto se detiene (velocidad GPS ≈ 0 durante ≥ 1 s) en los 40 m previos a la señal. No puede saber si la rueda está exactamente en la línea (error GPS 5–15 m).")
                    Text("• Ceda el paso: mide la velocidad mínima al llegar. No sabe si había tráfico al que ceder.")
                    Text("• Señales y límites vienen de OpenStreetMap y pueden faltar o sobrar: revísalas en el mapa de cada ruta y añade/oculta las que no coincidan con la realidad.")
                    Text("• Lleva el móvil en soporte fijo y no lo manipules en marcha.")
                }
                .font(.footnote)
            }
            .navigationTitle("Prácticas A2")
            .navigationDestination(for: PracticeRoute.self) { RouteDetailView(route: $0) }
        }
    }
}
