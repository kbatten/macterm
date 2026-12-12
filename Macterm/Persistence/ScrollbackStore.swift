import Foundation

/// A pane's saved scrollback, keyed by `Pane.id`, stored as one text file per
/// pane under the app's support directory. Macterm saves a local pane's
/// scrollback when the app terminates (`AppState.savePaneScrollbacks`) and
/// replays it the next time the pane opens a session that the server did not
/// keep (`SurfaceChannelHost.paneScrollbackRestore`). The server's own replay
/// covers the rest, so a file is consumed (read and deleted) on restore and
/// never stacks on a live session.
enum ScrollbackStore {
    /// The root that holds every pane's saved scrollback on this Mac.
    static var root: URL {
        FileStorage.appSupportDirectory().appendingPathComponent("scrollback", isDirectory: true)
    }

    /// The file of one pane under `root`.
    static func file(paneID: UUID, root: URL) -> URL {
        root.appendingPathComponent("pane_\(paneID.uuidString).txt", isDirectory: false)
    }

    /// Writes `text` as the pane's saved scrollback, replacing any file already
    /// there. Returns false when the write failed; the pane then restores nothing.
    @discardableResult
    static func save(paneID: UUID, text: String, root: URL? = nil) -> Bool {
        let root = root ?? self.root
        let url = file(paneID: paneID, root: root)
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Reads and deletes the pane's saved scrollback, so a restore happens once
    /// and never stacks on a live session. Returns nil when there is no file.
    static func consume(paneID: UUID, root: URL? = nil) -> String? {
        let url = file(paneID: paneID, root: root ?? self.root)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return text
    }

    /// Deletes the pane's saved scrollback without reading it.
    static func remove(paneID: UUID, root: URL? = nil) {
        try? FileManager.default.removeItem(at: file(paneID: paneID, root: root ?? self.root))
    }

    /// Deletes the saved scrollback of every pane whose id is not in `keeping`,
    /// so files of removed panes do not accumulate.
    static func prune(keeping: Set<UUID>, root: URL? = nil) {
        let root = root ?? self.root
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        let keepNames = Set(keeping.map { "pane_\($0.uuidString).txt" })
        for url in entries where url.pathExtension == "txt" {
            if !keepNames.contains(url.lastPathComponent) {
                try? fm.removeItem(at: url)
            }
        }
    }
}
