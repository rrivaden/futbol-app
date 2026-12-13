import FutbolCore
import SwiftUI
import UniformTypeIdentifiers
/// "Import FIT file" (task 9.31, phase 9 plan D11 and D13, Requirement 21.1; Android
/// `ImportEntry.kt`): `.fileImporter` for the imported type `com.garmin.fit` (declared in
/// `project.yml`), read inside `startAccessingSecurityScopedResource()`; no entitlement, no
/// persisted bookmark. A success opens the Match; "Not a Futbol activity" and "Import failed"
/// are shown under the button for a few seconds (`futbol.import.toast`).
///
/// Debug only: `-FutbolImportFixture <name>` feeds the bundled `<name>.fit` through the same
/// `FitImporter` entry once per launch (only the system picker and the security scope are
/// bypassed).
struct ImportEntry: View {
    static let fitType = UTType(importedAs: "com.garmin.fit")
    var onImported: (String) -> Void = { _ in }
    @State private var picking = false
    @State private var busy = false
    @State private var toast: String?
    @MainActor private static var fixtureDone = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(PhoneText.importFit) { picking = true }
                .disabled(busy)
                .accessibilityIdentifier("futbol.import")
            if let toast {
                Text(toast)
                    .font(.footnote)
                    .foregroundStyle(PhoneTheme.muted)
                    .accessibilityIdentifier("futbol.import.toast")
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [Self.fitType]) { result in
            guard case .success(let url) = result else { return }
            Task { await run(url, scoped: true) }
        }
        .task { await debugFixture() }
    }
    private func debugFixture() async {
        #if DEBUG
        guard !Self.fixtureDone, let name = DebugLaunch.current.importFixture else { return }
        Self.fixtureDone = true
        let base = name.hasSuffix(".fit") ? String(name.dropLast(4)) : name
        guard let url = Bundle.main.url(forResource: base, withExtension: "fit") else {
            show(.failed("fixture"))
            return
        }
        await run(url, scoped: false)
        #endif
    }
    private func run(_ url: URL, scoped: Bool) async {
        busy = true
        defer { busy = false }
        let access = scoped && url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let services = AppServices.shared
        let importer = FitImporter(store: services.store, log: services.log, decoder: FitSdkDecoder())
        let result = await importer.import(FileFitSource(url: url))
        show(result)
    }
    private func show(_ result: ImportResult) {
        if case .imported(let id, _) = result {
            toast = nil
            onImported(id)
            return
        }
        let text = result.toastText
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if toast == text { toast = nil }
        }
    }
}
