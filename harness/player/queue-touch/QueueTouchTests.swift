import XCTest
import Vision

final class QueueTouchTests: XCTestCase {
    let app = XCUIApplication()
    var header: XCUIElement { app.staticTexts["player-header"] }
    var table: XCUIElement { app.tables["retrine.queue"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func grip() -> XCUICoordinate {
        let cell = table.cells.containing(NSPredicate(format: "label == %@", "Song 2")).firstMatch
        XCTAssertTrue(cell.exists, app.debugDescription)
        return cell.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -28, dy: 0))
    }

    func testPullStartingOnGripDoesNotDismiss() {
        app.launchArguments = ["-updateOnTouch"]
        app.launch()
        let start = grip()
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 360)),
                    withVelocity: XCUIGestureVelocity(rawValue: 4800), thenHoldForDuration: 0)
        XCTAssertNotEqual(header.label, "Dismissed")
        XCTAssertTrue(table.isHittable)

        let title = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 140)))
        XCTAssertEqual(header.label, "Dismissed")
    }

    func testQuickGripDragSubmitsReorder() {
        app.launchArguments = ["-delayForQueuePan"]
        app.launch()
        let target = table.cells.containing(NSPredicate(format: "label == %@", "Song 0")).firstMatch
        let drop = target.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.1))
        grip().press(forDuration: 0, thenDragTo: drop, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertEqual(header.label, "Song 2 at 0")
    }

    func testAutoscrollingDrop() throws {
        app.launch()
        let bottom = table.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.99))
        grip().press(forDuration: 0.35, thenDragTo: bottom, withVelocity: .slow, thenHoldForDuration: 6)
        let slot = Int(header.label.components(separatedBy: " ").last ?? "") ?? -1
        XCTAssertGreaterThan(slot, 12, "Drop must be beyond the initially visible rows: \(header.label)")
        let screenshot = app.screenshot()
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = "Autoscrolled drop"
        picture.lifetime = .keepAlways
        add(picture)
        let titles = VNRecognizeTextRequest()
        titles.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: XCTUnwrap(screenshot.image.cgImage)).perform([titles])
        let visible = titles.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
        for i in 1...4 {
            XCTAssertTrue(visible.contains("Song \(slot - i)"), "Missing title after drop: \(visible)")
        }
        let row = table.cells.containing(NSPredicate(format: "label == %@", "Song \(slot - 5)")).firstMatch
        XCTAssertTrue(row.isHittable)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let before = row.frame.midY
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 180)))
        XCTAssertNotEqual(header.label, "Dismissed")
        XCTAssertGreaterThan(row.frame.midY, before)
    }

    func testPullFromToggleScrollsQueue() {
        app.launch()
        let song = table.cells.containing(NSPredicate(format: "label == %@", "Song 2")).firstMatch
        let before = song.frame.midY
        let toggle = app.buttons["AutoMix"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        toggle.press(forDuration: 0, thenDragTo: toggle.withOffset(CGVector(dx: 0, dy: -90)))
        XCTAssertLessThan(song.frame.midY, before)
    }
}
