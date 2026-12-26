import XCTest
@testable import Strata

/// The list must never look like it shows one file twice.
final class ListingTests: XCTestCase {
    private func file(_ path: String, _ size: Int64) -> Node { Node(url: URL(fileURLWithPath: path), isDirectory: false, size: size, fileCount: 1) }
    private func folder(_ path: String) -> Node { Node(url: URL(fileURLWithPath: path, isDirectory: true), isDirectory: true) }

    func testSameNameAndSizeFoldIntoOneRowWithoutLosingFiles() {
        let rows = RowGroup.build([file("/r/a/x.js", 50), file("/r/big", 90), file("/r/b/x.js", 50),
                                   file("/r/c/x.js", 49), file("/r/c/y.js", 50)], limit: 300)
        XCTAssertEqual(rows.map { $0.nodes.count }, [1, 2, 1, 1])
        XCTAssertEqual(rows.map(\.first.name), ["big", "x.js", "y.js", "x.js"], "different size or name stays separate")
    }

    func testNestedFoldersWithTheSameNameAreNotSummed() {
        let outer = folder("/r/x"), inner = folder("/r/x/x")
        outer.size = 50; inner.size = 50
        XCTAssertEqual(RowGroup.build([outer, inner], limit: 300).count, 2)
    }

    func testLimitCountsRowsNotFiles() {
        let rows = RowGroup.build([file("/a/x", 9), file("/b/x", 9), file("/c/x", 9), file("/y", 8), file("/z", 7)], limit: 2)
        XCTAssertEqual(rows.map { $0.nodes.count }, [3, 1])
    }

    func testLabelsDifferWhenOnlyTheMiddleOfThePathDiffers() {
        let labels = PathLabel.distinct([file("/r/lib/AAA/data/f", 1), file("/r/lib/BBB/data/f", 1)], base: folder("/r"))
        XCTAssertEqual(labels, ["…/AAA/…", "…/BBB/…"])
    }

    func testRelativePathKeepsItsSlashesWhenScanningTheWholeDisk() {
        XCTAssertEqual(PathLabel.relative(file("/Users/me/f", 1), to: folder("/")), "Users/me")
        XCTAssertEqual(PathLabel.relative(file("/r/f", 1), to: folder("/r")), "")
    }

    func testHardLinksAreNotOfferedAsDeletableDuplicates() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.bin")
        try Data(repeating: 3, count: 2 * 1_048_576).write(to: a)
        try fm.linkItem(at: a, to: dir.appendingPathComponent("b.bin"))
        XCTAssertTrue(DuplicateFinder().find(in: Scanner().scan(dir)).isEmpty)
    }

    func testEachTabListsTheRightItemsFromTheWholeSubtree() {
        let root = folder("/r"), hidden = folder("/r/.cache"), inner = file("/r/.cache/.Movie", 5), movie = file("/r/movie.mp4", 9)
        hidden.children = [inner]; hidden.size = 5
        let link = Node(url: URL(fileURLWithPath: "/r/movie-link"), isDirectory: false, isSymlink: true, fileCount: 1)
        root.children = [movie, hidden, link]
        func names(_ m: ListMode, _ q: String) -> [String]? { Listing().rows(in: root, mode: m, query: q)?.map(\.first.name) }
        XCTAssertEqual(names(.largest, ""), ["movie.mp4", ".Movie"], "links take no space")
        XCTAssertEqual(names(.hidden, ""), [".cache"], "contents of a hidden folder are not listed twice")
        XCTAssertEqual(names(.hidden, "MOVIE"), [".Movie"])
        XCTAssertEqual(names(.folders, "movie"), ["movie.mp4", ".Movie", "movie-link"])
    }

    func testSearchFindsEveryMatchAcrossChunks() {
        let root = folder("/r")
        root.children = (0..<45_000).map { file("/r/f\($0)", Int64($0)) }
        let rows = Listing().rows(in: root, mode: .largest, query: "f4499")
        XCTAssertEqual(rows?.count, 11, "f4499 and f44990...f44999")
    }

    func testCancelledListingReturnsNothing() {
        let root = folder("/r"), l = Listing()
        root.children = [file("/r/a", 1)]
        l.cancel()
        XCTAssertNil(l.rows(in: root, mode: .largest, query: ""))
    }

    func testSearchIgnoresCaseIncludingTurkishLetters() {
        for (name, query) in [("İndirilenler", "indir"), ("indir", "İNDİR"), ("IŞIK", "ışık"), ("ışık", "IŞIK"),
                              ("Portfo\u{308}y.mp3", "PORTFÖY"), ("README", "readme"), ("a", "")] {
            XCTAssertTrue(NameMatch(query).matches(name), "\(query) should find \(name)")
        }
        XCTAssertFalse(NameMatch("simulator").matches("simulato"))
        XCTAssertFalse(NameMatch("a").matches(""))
    }
}
