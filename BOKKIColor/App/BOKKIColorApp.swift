import SwiftUI

@main
struct BOKKIColorApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let page = UserDefaults.standard.string(forKey: "previewPage") {
                PreviewPage(page: page)
            } else {
                HomeView()
            }
            #else
            HomeView()
            #endif
        }
    }
}

#if DEBUG
// Direct routes for capturing actual app screens without modifying a user's charts or settings.
private struct PreviewPage: View {
    let page: String
    @State private var patch = ChartCatalog.cc24.patches[1]

    var body: some View {
        switch page {
        case "look", "qr", "guide": LookChartScreen()
        case "display": DisplayCheckView()
        case "settings": SettingsView()
        case "reference": ReferenceChartScreen()
        case "detail": PatchDetailView(patch: $patch, original: ChartCatalog.cc24.patches[1], editable: true)
        case "edit":
            NavigationStack {
                PatchColorEditor(patch: $patch, original: ChartCatalog.cc24.patches[1], space: .displayP3)
            }
        default: HomeView()
        }
    }
}

#Preview("BOKKI Chart · 전체 앱") {
    HomeView()
}

#Preview("BOKKI LOOK") {
    LookChartScreen()
}
#endif
