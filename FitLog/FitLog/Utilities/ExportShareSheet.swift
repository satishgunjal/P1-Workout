import UIKit

/// The share sheet for a backup export (roadmap (bs), 2026-10-10). Wraps `UIActivityViewController` so the
/// export copy in `tmp/` is deleted once iOS reports the share FINISHED — never mid-transfer. The two
/// backstops (the launch sweep and the pre-export sweep) cover a share that never reports.
enum ExportShareSheet {

    /// A share sheet for the export container at `url` that deletes THAT copy (and nothing else) when the
    /// share finishes (`TempFileSweeper.shareFinished`).
    static func activityController(
        sharing url: URL,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        remove: @escaping TempFileSweeper.Remover = TempFileSweeper.defaultRemover
    ) -> UIActivityViewController {
        let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        av.completionWithItemsHandler = { activityType, completed, _, _ in
            guard TempFileSweeper.shareFinished(activityChosen: activityType != nil, completed: completed)
            else { return }
            TempFileSweeper.removeExportCopy(url, in: temporaryDirectory, remove: remove)
        }
        return av
    }
}
