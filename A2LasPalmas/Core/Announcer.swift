import Foundation

/// Decide qué indicación de maniobra decir y cuándo, según distancia y velocidad.
final class Announcer {
    private let steps: [RouteStep]
    private var farDone = Set<Int>()
    private var nearDone = Set<Int>()
    private(set) var nextIndex = 1

    init(steps: [RouteStep]) { self.steps = steps }

    var firstText: String? { steps.first?.text }

    func nextStep(after s: Double) -> (index: Int, step: RouteStep)? {
        var i = max(1, nextIndex)
        while i < steps.count && steps[i].s < s - 5 { i += 1 }
        nextIndex = i
        return i < steps.count ? (i, steps[i]) : nil
    }

    /// Devuelve el texto a decir ahora (o nil).
    func update(s: Double, speedMS: Double) -> String? {
        guard let next = nextStep(after: s) else { return nil }
        let i = next.index, step = next.step
        let d = step.s - s
        let v = max(speedMS, 5)                  // ≥ 18 km/h para el cálculo
        let far = max(150, v * 12)               // ≈ 12 s de antelación
        let near = max(35, v * 4)                // ≈ 4 s de antelación
        if d <= near && !nearDone.contains(i) {
            nearDone.insert(i); farDone.insert(i)
            var text = step.text
            if i + 1 < steps.count, steps[i + 1].s - step.s < 70, steps[i + 1].type != "arrive" {
                text += " Y a continuación, " + lowerFirst(steps[i + 1].text)
                farDone.insert(i + 1)
            }
            return text
        }
        if d <= far && d > near + 20 && !farDone.contains(i) {
            farDone.insert(i)
            return "En \(roundDistance(d)) metros, " + lowerFirst(step.text)
        }
        return nil
    }

    private func roundDistance(_ d: Double) -> Int {
        d >= 300 ? Int((d / 100).rounded()) * 100 : Int((d / 50).rounded()) * 50
    }
    private func lowerFirst(_ t: String) -> String {
        guard let f = t.first else { return t }
        return f.lowercased() + t.dropFirst()
    }
}
