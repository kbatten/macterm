import Foundation
@testable import Macterm
import Testing

struct ScrollbackStoreTests {
    /// A fresh temporary root, removed after the test.
    private func makeTempRoot(_ name: String = "scrollback") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macterm-\(name)-\(UUID().uuidString)", isDirectory: true)
    }

    @Test
    func save_then_consume_returns_the_text_and_deletes_the_file() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()

        #expect(ScrollbackStore.save(paneID: paneID, text: "hello\nworld\n", root: root))
        #expect(FileManager.default.fileExists(atPath: ScrollbackStore.file(paneID: paneID, root: root).path))

        let restored = ScrollbackStore.consume(paneID: paneID, root: root)
        #expect(restored == "hello\nworld\n")
        #expect(!FileManager.default.fileExists(atPath: ScrollbackStore.file(paneID: paneID, root: root).path))
    }

    @Test
    func consume_with_no_file_returns_nil() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(ScrollbackStore.consume(paneID: UUID(), root: root) == nil)
    }

    @Test
    func consume_twice_returns_nil_the_second_time() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()
        ScrollbackStore.save(paneID: paneID, text: "once\n", root: root)

        #expect(ScrollbackStore.consume(paneID: paneID, root: root) == "once\n")
        #expect(ScrollbackStore.consume(paneID: paneID, root: root) == nil)
    }

    @Test
    func save_replaces_an_existing_file() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()
        ScrollbackStore.save(paneID: paneID, text: "first\n", root: root)
        ScrollbackStore.save(paneID: paneID, text: "second\n", root: root)

        #expect(ScrollbackStore.consume(paneID: paneID, root: root) == "second\n")
    }

    @Test
    func remove_deletes_the_file() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paneID = UUID()
        ScrollbackStore.save(paneID: paneID, text: "x\n", root: root)

        ScrollbackStore.remove(paneID: paneID, root: root)
        #expect(!FileManager.default.fileExists(atPath: ScrollbackStore.file(paneID: paneID, root: root).path))
    }

    @Test
    func prune_keeps_only_the_panes_in_the_set() {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let keep = UUID()
        let drop = UUID()
        ScrollbackStore.save(paneID: keep, text: "keep\n", root: root)
        ScrollbackStore.save(paneID: drop, text: "drop\n", root: root)

        ScrollbackStore.prune(keeping: [keep], root: root)

        #expect(ScrollbackStore.consume(paneID: keep, root: root) == "keep\n")
        #expect(ScrollbackStore.consume(paneID: drop, root: root) == nil)
    }
}
