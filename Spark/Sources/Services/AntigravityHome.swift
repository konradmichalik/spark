import Foundation

/// The Antigravity CLI's data directory. `agy` keeps it under the Gemini folder.
enum AntigravityHome {
    static func directory(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
    }
}
