import Foundation

/// Resolves paths into the repo-root `Fixtures/` directory using the test
/// file's own compile-time path, since SPM doesn't bundle that directory as
/// a resource for this target (it's shared with `Tools/gesture-record`,
/// which writes into it directly).
enum FixtureLocator {
    static var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // FixtureLocator.swift -> Support/
            .deletingLastPathComponent() // Support/ -> GestureEngineTests/
            .deletingLastPathComponent() // GestureEngineTests/ -> Tests/
            .deletingLastPathComponent() // Tests/ -> repo root
            .appendingPathComponent("Fixtures")
    }

    static func url(for fixtureName: String) -> URL {
        fixturesDirectory.appendingPathComponent(fixtureName)
    }
}
