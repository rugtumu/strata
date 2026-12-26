import XCTest
@testable import Strata

/// Deleting a "duplicate" is destructive, so the finder must only group byte-identical files.
final class DuplicateFinderTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ name: String, _ bytes: Int, fill: UInt8, lastByte: UInt8? = nil) throws {
        var d = Data(repeating: fill, count: bytes)
        if let b = lastByte { d[bytes - 1] = b }
        try d.write(to: dir.appendingPathComponent(name))
    }

    func testOnlyIdenticalLargeFilesAreGrouped() throws {
        let mb = 2 * 1_048_576
        try write("a.bin", mb, fill: 7)
        try write("sub/a-copy.bin", mb, fill: 7)
        // Same size and same first 64 KB, differs only at the end: must NOT be called a duplicate.
        try write("near-miss.bin", mb, fill: 7, lastByte: 9)
        // Identical but under the 1 MB threshold: ignored.
        try write("small1.bin", 1000, fill: 1)
        try write("sub/small2.bin", 1000, fill: 1)

        let root = Scanner().scan(dir)
        let groups = DuplicateFinder().find(in: root)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].files.map(\.name)), ["a.bin", "a-copy.bin"])
        XCTAssertEqual(groups[0].wasted, groups[0].size, "two copies waste exactly one file's size")
    }
}
