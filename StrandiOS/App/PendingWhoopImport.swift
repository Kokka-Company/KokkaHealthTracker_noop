import Foundation

/// Imports a WHOOP export that was copied into the app's container from a Mac
/// (`xcrun devicectl device copy to --domain-type appDataContainer …`), so the
/// owner's history can be loaded without going through the Files picker.
///
/// Drop the export `.zip` into `Documents/PendingImport/`. On the next launch
/// the file is moved to a temporary folder (so it is never imported twice) and
/// handed to the same `importWhoop(url:)` path the Data Sources screen uses.
enum PendingWhoopImport {
    static let folderName = "PendingImport"

    @MainActor
    static func run(model: AppModel) {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let folder = docs.appendingPathComponent(folderName, isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
              let zip = files.first(where: { $0.pathExtension.lowercased() == "zip" })
        else { return }

        let claimed = fm.temporaryDirectory
            .appendingPathComponent("whoop-import-\(UUID().uuidString)")
            .appendingPathExtension("zip")
        do {
            try fm.moveItem(at: zip, to: claimed)
        } catch {
            return
        }
        model.importWhoop(url: claimed)
    }
}
