import Foundation

/// Señales añadidas por el usuario y señales OSM ocultadas (falsos positivos).
@MainActor
final class SignStore: ObservableObject {
    struct FileModel: Codable { var signs: [TrafficSign]; var hidden: [String] }

    @Published private(set) var userSigns: [TrafficSign] = []
    @Published private(set) var hidden: Set<String> = []

    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("mis_senales.json")
    }

    init() { load() }

    func load() {
        guard let d = try? Data(contentsOf: Self.fileURL), let m = try? JSONDecoder().decode(FileModel.self, from: d) else { return }
        userSigns = m.signs; hidden = Set(m.hidden)
    }

    private func save() {
        let m = FileModel(signs: userSigns, hidden: Array(hidden))
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: Self.fileURL, options: .atomic) }
    }

    func add(kind: SignKind, at p: LatLon, bearing: Double?) {
        userSigns.append(TrafficSign(id: "user:\(UUID().uuidString)", kind: kind, lat: p.lat, lon: p.lon,
                                     origin: .user, appliesBearing: bearing))
        save()
    }

    func remove(_ id: String) { userSigns.removeAll { $0.id == id }; save() }
    func toggleHidden(_ id: String) { if hidden.contains(id) { hidden.remove(id) } else { hidden.insert(id) }; save() }

    func importFile(_ url: URL) throws {
        let d = try Data(contentsOf: url)
        let m = try JSONDecoder().decode(FileModel.self, from: d)
        let existing = Set(userSigns.map(\.id))
        userSigns += m.signs.filter { !existing.contains($0.id) }
        hidden.formUnion(m.hidden)
        save()
    }
}
