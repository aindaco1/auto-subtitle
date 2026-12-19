#if SIRI_PREVIEW && os(macOS) && arch(arm64) && compiler(>=6.4) && canImport(AppIntents, _version: 301.2.12.2)
import AppIntents
import XCTest

@testable import AutoSubtitleApp

@available(macOS 27.3, *)
@MainActor
final class SiriPreviewTests: XCTestCase {
    func testTimingAndFastReview() async throws {
        func report(_ rate: Double, _ accepted: Bool = true) throws -> SubtitleReview {
            let json = #"{"schema":1,"output":"local","evidence":{"accepted":\#(accepted),"transform":{"scale":\#(rate),"offset":-2}},"warnings":[{"issues":[],"startMs":3000,"charactersPerSecond":21},{"issues":[]},{"issues":[],"startMs":1000,"charactersPerSecond":35}]}"#
            return try JSONDecoder().decode(SubtitleReview.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try report(1).timing.contains("earlier"))
        XCTAssertTrue(try report(1.001).timing.contains("+3.60"))
        XCTAssertTrue(try report(1.01, false).timing.contains("disagree"))
        let rows = try report(1).fast
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.first?.contains("00:00:01.000") == true)
        do { _ = try await SubtitleReview.load(); XCTFail("No result") }
        catch SubtitleReview.Failure.unavailable {}
    }

    func testStatusIsBoundedAndUnavailableBeforeLaunch() async throws {
        let report = SubtitleStatusIntent.status
        XCTAssertEqual(report(false, false, false), "Idle")
        XCTAssertEqual(report(true, true, true), "Working")
        XCTAssertEqual(report(false, true, false), "Ready to save")
        XCTAssertEqual(report(false, true, true), "Saved")
        let result = try await SubtitleStatusIntent().perform()
        XCTAssertEqual(result.value, "Status unavailable")
    }
}
#endif
