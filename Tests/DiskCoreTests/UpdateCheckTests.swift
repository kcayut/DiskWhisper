import XCTest
@testable import DiskMonitor

final class UpdateCheckTests: XCTestCase {
    private let candidate = ["CFBundleShortVersionString": "1.0.0", "DWChannel": "RC 6"]
    private let stable = ["CFBundleShortVersionString": "1.0.0"]

    private func check(_ info: [String: String], _ json: String, status: Int = 200) async -> UpdateCheck {
        await UpdateCheck.check(info: info) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.absoluteString, "https://api.github.com/repos/kcayut/DiskWhisper/releases?per_page=100&page=1")
            XCTAssertNil(request.httpBody)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testCandidateComparesNumericallyAndIgnoresDraftsAndUnrelatedTags() async {
        let result = await check(candidate, """
            [{"tag_name":"v1.0.0-rc.10","draft":false,"prerelease":true},
             {"tag_name":"v1.0.0-rc.9","draft":false,"prerelease":true},
             {"tag_name":"v2.0.0","draft":true,"prerelease":false},
             {"tag_name":"v3.0.0/other","draft":false,"prerelease":false}]
            """)
        XCTAssertEqual(result, .available("v1.0.0-rc.10"))
    }

    func testFinalSupersedesCandidateAndStableSkipsPrereleases() async {
        let final = await check(candidate, #"[{"tag_name":"v1.0.0","draft":false,"prerelease":false}]"#)
        XCTAssertEqual(final, .available("v1.0.0"))
        let next = await check(stable, """
            [{"tag_name":"v2.0.0-rc.1","draft":false,"prerelease":false},
             {"tag_name":"v2.0.0","draft":false,"prerelease":true},
             {"tag_name":"v1.9.0","draft":false,"prerelease":false},
             {"tag_name":"1.10.0","draft":false,"prerelease":false}]
            """)
        XCTAssertEqual(next, .available("1.10.0"))
    }

    func testNoUpdateForEmptyListSameOrOlderVersion() async {
        let empty = await check(stable, "[]")
        XCTAssertEqual(empty, .current)
        let same = await check(candidate, """
            [{"tag_name":"v1.0.0-rc.6","draft":false,"prerelease":true},
             {"tag_name":"v1.0.0-rc.5","draft":false,"prerelease":true}]
            """)
        XCTAssertEqual(same, .current)
    }

    func testLooksBeyondFirstPage() async {
        var page = 0
        let result = await UpdateCheck.check(info: stable) { request in
            page += 1
            let url = try XCTUnwrap(request.url)
            XCTAssertTrue(url.absoluteString.hasSuffix("&page=\(page)"))
            let old = #"{"tag_name":"v1.0.0","draft":false,"prerelease":false}"#
            let json = page == 1 ? "[" + Array(repeating: old, count: 100).joined(separator: ",") + "]"
                : #"[{"tag_name":"v1.0.1","draft":false,"prerelease":false}]"#
            return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(page, 2)
        XCTAssertEqual(result, .available("v1.0.1"))
    }

    func testFailuresNeverClaimCurrent() async {
        let offline = await UpdateCheck.check(info: candidate) { _ in throw URLError(.notConnectedToInternet) }
        let limited = await check(candidate, "[]", status: 403)
        let malformed = await check(candidate, "invalid")
        let missingVersion = await check([:], "[]")
        XCTAssertEqual([offline, limited, malformed, missingVersion], Array(repeating: .failed, count: 4))
    }
}
