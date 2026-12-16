import CoreGraphics
import XCTest

// PROCEDURAL: drives the Simulator's virtual camera through the public interface.
final class PointingUITests: XCTestCase {
    @MainActor
    func testPointingConfirmationTapFallbackAndNoteRecovery() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let viewport = app.descendants(matching: .any)["virtual-camera-viewport"].firstMatch
        XCTAssertTrue(viewport.waitForExistence(timeout: 8))
        waitForFrame("front", in: viewport)

        let confirmation = app.buttons["confirm-pointing"]
        let taxiway = app.staticTexts["Parallel taxiway · anchored"]
        let runway = app.staticTexts["Runway 09 · anchored"]
        let note = "Taxiway check."

        // Raster fractions projected at diagram u = 0.31 from the bundled front/reacquire
        // homographies. Choosing a point away from centre avoids the map's target buttons.
        let frontTaxiway = CGVector(dx: 0.429527565, dy: 0.558997022)
        let frontRunway = CGVector(dx: 0.428772488, dy: 0.612510701)
        let reacquiredTaxiway = CGVector(dx: 0.443083993, dy: 0.519136015)
        let reacquiredRunway = CGVector(dx: 0.436952384, dy: 0.571548205)

        viewport.coordinate(withNormalizedOffset: frontTaxiway).press(forDuration: 0.6)
        waitForConfirmation("Confirm Parallel taxiway", button: confirmation)
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Confirm parallel taxiway"
        preview.lifetime = .keepAlways
        add(preview)
        XCTAssertFalse(taxiway.exists, "A held point must wait for explicit confirmation.")
        confirmation.tap()
        XCTAssertTrue(taxiway.waitForExistence(timeout: 5))

        let editor = app.descendants(matching: .any)["Your location note"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(note)
        app.buttons["Save note"].tap()
        let savedNote = app.staticTexts[note]
        XCTAssertTrue(savedNote.waitForExistence(timeout: 5))

        viewport.coordinate(withNormalizedOffset: frontRunway).tap()
        XCTAssertTrue(runway.waitForExistence(timeout: 5), "A direct tap must also select a target.")
        XCTAssertFalse(savedNote.exists, "The taxiway note must stay hidden while the runway is selected.")

        for frame in ["tilt", "near", "partial-cover", "diagram lost", "reacquire"] {
            viewport.swipeLeft()
            waitForFrame(frame, in: viewport)
            if frame == "diagram lost" {
                XCTAssertFalse(runway.exists)
                XCTAssertFalse(confirmation.exists)
            }
        }

        viewport.coordinate(withNormalizedOffset: reacquiredRunway).press(forDuration: 0.6)
        waitForConfirmation("Confirm Runway 09", button: confirmation)
        XCTAssertFalse(runway.exists, "Reacquisition must not restore the prior selection by itself.")
        confirmation.tap()
        XCTAssertTrue(runway.waitForExistence(timeout: 5))
        XCTAssertFalse(savedNote.exists)

        viewport.coordinate(withNormalizedOffset: reacquiredTaxiway).tap()
        XCTAssertTrue(taxiway.waitForExistence(timeout: 5))
        XCTAssertTrue(savedNote.waitForExistence(timeout: 5))
        #else
        throw XCTSkip("This test uses the Simulator’s virtual camera controls.")
        #endif
    }

    @MainActor
    func testGapTapOverrideAndRotationClearPendingPoint() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        let view = app.images["virtual-camera-viewport"]
        XCTAssertTrue(view.waitForExistence(timeout: 8))
        waitForFrame("front", in: view)
        let button = app.buttons["confirm-pointing"]
        let taxi = CGVector(dx:0.429527565, dy:0.558997022)
        let gap = CGVector(dx:0.429, dy:0.585)
        let runway = CGVector(dx:0.428772488, dy:0.612510701)
        view.coordinate(withNormalizedOffset: taxi).press(forDuration:0.6)
        waitForConfirmation("Confirm Parallel taxiway", button:button)
        view.coordinate(withNormalizedOffset: gap).press(forDuration:0.7)
        XCTAssertFalse(button.exists)
        XCTAssertFalse(app.staticTexts["Parallel taxiway · anchored"].exists)
        view.coordinate(withNormalizedOffset: taxi).press(forDuration:0.6)
        waitForConfirmation("Confirm Parallel taxiway", button:button)
        view.coordinate(withNormalizedOffset: runway).tap()
        XCTAssertTrue(app.staticTexts["Runway 09 · anchored"].waitForExistence(timeout:5))
        XCTAssertFalse(button.exists)
        view.coordinate(withNormalizedOffset: taxi).press(forDuration:0.6)
        waitForConfirmation("Confirm Parallel taxiway", button:button)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertFalse(button.exists)
        #else
        throw XCTSkip("Exercises the registered virtual camera.")
        #endif
    }

    @MainActor
    private func waitForFrame(_ name: String, in viewport: XCUIElement) {
        let status = name == "reacquire"
            ? NSPredicate(format: "value CONTAINS[c] %@ AND NOT value CONTAINS[c] %@", name, "diagram lost")
            : NSPredicate(format: "value CONTAINS[c] %@", name)
        let frame = XCTNSPredicateExpectation(predicate: status, object: viewport)
        XCTAssertEqual(XCTWaiter.wait(for: [frame], timeout: 6), .completed, "Expected camera view \(name).")
    }

    @MainActor
    private func waitForConfirmation(_ label: String, button: XCUIElement) {
        let actionable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true AND enabled == true AND label == %@", label),
            object: button
        )
        XCTAssertEqual(XCTWaiter.wait(for: [actionable], timeout: 6), .completed, "Expected \(label).")
    }
}
