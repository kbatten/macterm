import Foundation
@testable import Macterm
import Testing

struct PaneHistoryTests {
    /// A fresh temporary root, removed after the test.
    private func makeTempRoot(_ name: String = "pane-history") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macterm-\(name)-\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: - ensureLocal

    @Test
    func ensure_local_writes_the_four_dotfiles() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()

        let dir = PaneHistory.ensureLocal(paneID: paneID, root: root)
        #expect(dir == PaneHistory.directory(paneID: paneID, root: root))

        for file in PaneHistory.dotfiles {
            let url = try #require(dir?.appendingPathComponent(file.name))
            #expect(FileManager.default.fileExists(atPath: url.path))
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(text == file.content)
        }
    }

    @Test
    func ensure_local_is_idempotent() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()

        _ = PaneHistory.ensureLocal(paneID: paneID, root: root)
        let dir = PaneHistory.ensureLocal(paneID: paneID, root: root)

        for file in PaneHistory.dotfiles {
            let text = try String(contentsOf: #require(dir?.appendingPathComponent(file.name)), encoding: .utf8)
            #expect(text == file.content)
        }
    }

    @Test
    func ensure_local_keeps_an_existing_history() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()
        let dir = try #require(PaneHistory.ensureLocal(paneID: paneID, root: root))

        let history = dir.appendingPathComponent(".zsh_history")
        try "old command\n".write(to: history, atomically: true, encoding: .utf8)

        _ = PaneHistory.ensureLocal(paneID: paneID, root: root)

        let text = try String(contentsOf: history, encoding: .utf8)
        #expect(text == "old command\n")
    }

    @Test
    func directory_keys_off_the_pane_id() {
        let root = URL(fileURLWithPath: "/tmp/root", isDirectory: true)
        let a = UUID()
        let b = UUID()
        let dirA = PaneHistory.directory(paneID: a, root: root)
        #expect(PaneHistory.directory(paneID: b, root: root) != dirA)
        #expect(PaneHistory.directory(paneID: a, root: root) == dirA)
        #expect(dirA.lastPathComponent == "pane_\(a.uuidString)")
    }

    // MARK: - remoteSetupScript

    @Test
    func shell_single_quoted_escapes_an_apostrophe() {
        #expect(PaneHistory.shellSingleQuoted("plain") == "'plain'")
        #expect(PaneHistory.shellSingleQuoted("folder's") == "'folder'\\''s'")
    }

    /// Runs the remote setup segment in a temporary `$HOME` and checks that the
    /// dotfiles it writes are the same bytes as the local ones. The host writes
    /// each file with `printf '%s\n'`, one argument per line; this is the claim
    /// that one copy of the content serves a local pane and a host.
    @Test
    func remote_setup_writes_the_same_bytes_as_a_local_pane() throws {
        let home = makeTempRoot("pane-history-home")
        defer { try? FileManager.default.removeItem(at: home) }
        let paneID = UUID()

        let output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // `$0` is "sh", `$1` is the directory (unused here), `$2` is the pane id.
        process.arguments = ["-c", PaneHistory.remoteSetupScript(), "sh", "/", paneID.uuidString]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let data = output.fileHandleForReading.readDataToEndOfFile()
        #expect(data.isEmpty, "the setup segment must print nothing")

        let dir = home
            .appendingPathComponent(PaneHistory.remoteHistoryRoot, isDirectory: true)
            .appendingPathComponent("pane_\(paneID.uuidString)", isDirectory: true)
        for file in PaneHistory.dotfiles {
            let text = try String(contentsOf: dir.appendingPathComponent(file.name), encoding: .utf8)
            #expect(text == file.content)
        }
    }

    @Test
    func remote_setup_does_nothing_without_a_pane_id() throws {
        let home = makeTempRoot("pane-history-home")
        defer { try? FileManager.default.removeItem(at: home) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // No `$2`, so the segment must skip.
        process.arguments = ["-c", PaneHistory.remoteSetupScript(), "sh", "/"]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let root = home.appendingPathComponent(PaneHistory.remoteHistoryRoot, isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
