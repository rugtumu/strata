import XCTest
@testable import Strata

final class ScannerTests: XCTestCase {
    /// A top-level entry that is the disk root under another name makes a full scan count everything twice.
    func testNoScannedTopLevelEntryIsTheDiskItself() throws {
        func id(_ path: String) -> String {
            var st = stat(); lstat(path, &st)
            return "\(st.st_dev):\(st.st_ino)"
        }
        let entries = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/"), includingPropertiesForKeys: nil)
        let mirrors = entries.map(\.path).filter { id($0) == id("/") && !Scanner.skipped.contains($0) }
        XCTAssertEqual(mirrors, [])
    }
}
