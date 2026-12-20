import Foundation

private struct ReleaseVersion: Comparable {
    let numbers: [Int]
    let rc: Int?

    init?(tag: String) {
        guard let match = tag.wholeMatch(of: #/v?([0-9]+)\.([0-9]+)\.([0-9]+)(?:-rc\.([0-9]+))?/#),
              let major = Int(match.1), let minor = Int(match.2), let patch = Int(match.3) else { return nil }
        numbers = [major, minor, patch]
        if let suffix = match.4 {
            guard let candidate = Int(suffix) else { return nil }
            rc = candidate
        } else {
            rc = nil
        }
    }

    init?(info: [String: Any]) {
        guard let base = info["CFBundleShortVersionString"] as? String else { return nil }
        // Distribution builds remove DWChannel. Candidate builds use e.g. "RC 6".
        if let channel = info["DWChannel"] as? String {
            guard channel.hasPrefix("RC ") else { return nil }
            self.init(tag: base + "-rc." + channel.dropFirst(3))
        } else {
            self.init(tag: base)
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.numbers != rhs.numbers { return lhs.numbers.lexicographicallyPrecedes(rhs.numbers) }
        guard let left = lhs.rc else { return false }
        guard let right = rhs.rc else { return true }
        return left < right
    }
}

enum UpdateCheck: Equatable {
    case idle, checking, current, failed
    case available(String)

    static let releases = URL(string: "https://github.com/kcayut/DiskWhisper/releases")!
    private static let session = URLSession(configuration: .ephemeral)

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    static func check(info: [String: Any],
                      fetch: (URLRequest) async throws -> (Data, URLResponse) = { try await session.data(for: $0) }) async -> Self {
        guard let installed = ReleaseVersion(info: info) else { return .failed }
        var newest = installed
        var result = Self.current
        var page = 1
        do {
            // GitHub's /latest omits the RCs used for public testing.
            while true {
                let url = URL(string: "https://api.github.com/repos/kcayut/DiskWhisper/releases?per_page=100&page=\(page)")!
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("DiskWhisper", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await fetch(request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .failed }
                let releases = try JSONDecoder().decode([Release].self, from: data)
                for release in releases where !release.draft {
                    guard let version = ReleaseVersion(tag: release.tag_name), version > newest else { continue }
                    if installed.rc == nil && (release.prerelease || version.rc != nil) { continue }
                    newest = version
                    result = .available(release.tag_name)
                }
                if releases.count < 100 { return result }
                page += 1
            }
        } catch {
            return .failed
        }
    }
}
