import XCTest
@testable import MomentumMenu

/// A build that is not the tagged release names its commit in Settings.
///
/// Regression: a local build from an untagged commit showed "2.6.0", the same
/// as the release, so a test build could not be told apart from it.
final class VersionLabelTests: XCTestCase {

    private struct Row {
        let name: String
        let version: String
        let commit: String?
        let label: String
    }

    private static let rows: [Row] = [
        Row(name: "tagged release", version: "2.6.0", commit: nil, label: "2.6.0"),
        Row(name: "another release", version: "2.10.1", commit: nil, label: "2.10.1"),
        Row(name: "untagged commit", version: "2.6.0", commit: "0fff2fe", label: "2.6.0 (0fff2fe)"),
        Row(name: "uncommitted changes", version: "2.6.0", commit: "0fff2fe-dirty", label: "2.6.0 (0fff2fe-dirty)"),
        Row(name: "empty commit stamp", version: "2.6.0", commit: "", label: "2.6.0"),
        Row(name: "no version in the bundle", version: "unknown", commit: "0fff2fe", label: "unknown (0fff2fe)"),
    ]

    func testLabel() {
        for row in Self.rows {
            XCTAssertEqual(Preferences.versionLabel(version: row.version, commit: row.commit), row.label, row.name)
        }
    }
}
