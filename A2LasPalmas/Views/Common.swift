import SwiftUI
import CoreLocation

extension LatLon {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

struct SignBadge: View {
    let kind: SignKind
    var dimmed = false
    var body: some View {
        Group {
            if kind == .stop {
                ZStack {
                    Image(systemName: "octagon.fill").font(.system(size: 26)).foregroundStyle(.red)
                    Text("STOP").font(.system(size: 7, weight: .black)).foregroundStyle(.white)
                }
            } else {
                Image(systemName: "triangle")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.red)
                    .background(Image(systemName: "triangle.fill").font(.system(size: 24)).foregroundStyle(.white))
                    .rotationEffect(.degrees(180))
            }
        }
        .opacity(dimmed ? 0.35 : 1)
        .shadow(radius: 1)
    }
}

extension Verdict {
    var color: Color {
        switch self { case .ok: .green; case .warn: .orange; case .bad: .red; case .unknown: .gray }
    }
    var icon: String {
        switch self { case .ok: "checkmark.circle.fill"; case .warn: "exclamationmark.triangle.fill"; case .bad: "xmark.octagon.fill"; case .unknown: "questionmark.circle" }
    }
}

func formatTime(_ t: TimeInterval) -> String {
    let s = Int(max(0, t)); return String(format: "%02d:%02d", s / 60, s % 60)
}
