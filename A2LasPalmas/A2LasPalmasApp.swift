import SwiftUI

@main
struct A2LasPalmasApp: App {
    @StateObject private var routes = RouteStore()
    @StateObject private var signs = SignStore()
    @StateObject private var reports = ReportStore()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(routes)
                .environmentObject(signs)
                .environmentObject(reports)
        }
    }
}
