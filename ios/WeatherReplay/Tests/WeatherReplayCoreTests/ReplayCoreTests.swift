// PROCEDURAL: semantic regression checks using the exported, immutable source data.
import XCTest
@testable import WeatherReplayCore
final class ReplayCoreTests:XCTestCase {
    func session() throws -> WeatherSession {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return WeatherSession(dataset:try ReplayDataset.load(Data(contentsOf:root.appendingPathComponent("Resources/WeatherReplay.json"))))
    }
    func testFogReceivedPrefixAndDelayedReport() throws {
        let s=try session();try s.selectCase("weather_runway_queues");try s.seek(625)
        XCTAssertEqual(try s.ask("Tell me when the movement is released").mode,"wait")
        try s.seek(750);XCTAssertEqual(s.currentTurn?.mode,"wait")
        try s.seek(823);XCTAssertEqual(s.currentTurn?.reportIds,["Q021"]);XCTAssertEqual(s.currentTurn?.notification,true)
        try s.seek(827);XCTAssertEqual(try s.ask("What is the movement release?").reportIds,["Q021"])
        try s.seek(625);XCTAssertNil(s.currentTurn);XCTAssertFalse(s.receivedReports.contains{$0.id=="Q021"})
    }
    func testClarificationRetainsPendingNotification() throws {
        let s=try session();try s.seek(625)
        XCTAssertEqual(try s.ask("Tell me when it clears").mode,"clarify")
        XCTAssertEqual(try s.ask("the movement release").mode,"wait")
        try s.seek(823);XCTAssertEqual(s.currentTurn?.notification,true)
        XCTAssertEqual(try s.ask("Is TRN999 released?").mode,"clarify")
    }
    func testRestrictionSubjectAndEverydayForecastQuestion() throws {
        let s=try session()
        for (time,id) in [(625.0,"Q015"),(750,"Q020"),(823,"Q020"),(827,"Q020")] {
            try s.seek(time);XCTAssertEqual(try s.ask("Has the restriction lifted?").reportIds,[id])
        }
        try s.seek(465);XCTAssertEqual(try s.ask("Would one extra chance to use the runway help?").provenance,"computed-forecast")
        XCTAssertEqual(try s.ask("Is it cleared?").mode,"clarify")
    }
    func testSnowSeparateChecks() throws {
        let s=try session();try s.selectCase("winter_surface_handover")
        for (cutoff,id) in [(128.0,"Q005"),(230,"Q006"),(291,"Q007"),(331,"Q008")] {
            try s.seek(cutoff);XCTAssertTrue(s.receivedReports.contains{$0.id==id})
            XCTAssertEqual(try s.ask("Notify me when movement is released").mode,"wait")
        }
        try s.seek(409);XCTAssertEqual(s.currentTurn?.mode,"answer");XCTAssertEqual(s.currentTurn?.reportIds,["Q009"])
    }
    func testNoteMemoryProvenanceAndRewind() throws {
        let s=try session();XCTAssertTrue(s.notes.isEmpty);try s.seek(625);try s.selectTarget("runway-09")
        let note=try s.saveNote("Check the separate movement release.")
        XCTAssertEqual(try s.ask("What did I write?").provenance,"user-annotation")
        XCTAssertTrue(s.currentTurn!.reportIds.isEmpty)
        s.handOver();XCTAssertNil(s.targetId);XCTAssertNil(s.currentTurn)
        try s.seek(750);try s.selectTarget("runway-09");try s.reopenNote(note.id);XCTAssertEqual(s.cutoff,625)
        try s.seek(624);XCTAssertThrowsError(try s.reopenNote(note.id));XCTAssertTrue(s.eligibleNotes.isEmpty)
    }
    func testNoteAnswerRequiresFreshSpatialSelectionAfterLoss() throws {
        let s=try session();try s.seek(625);try s.selectTarget("runway-09")
        let note=try s.saveNote("My private location reminder")
        XCTAssertTrue(try s.ask("What did I write?").text.contains(note.text))
        s.clearVisibleSelection()
        XCTAssertFalse(s.currentTurn!.text.contains(note.text))
        XCTAssertEqual(try s.ask("What did I write?").mode,"clarify")
        XCTAssertThrowsError(try s.reopenNote(note.id))
        XCTAssertEqual(try s.ask("Has the restriction lifted?").reportIds,["Q015"])
        try s.selectTarget("runway-09");try s.reopenNote(note.id)
        XCTAssertTrue(try s.ask("What did I write?").text.contains(note.text))
    }
    func testFrozenForecastOnlyAtExportedCutoff() throws {
        let s=try session();try s.seek(465)
        XCTAssertEqual(try s.ask("Show the queue forecast").provenance,"computed-forecast")
        try s.seek(466);XCTAssertEqual(try s.ask("Show the queue forecast").mode,"clarify")
    }
    func testFogAnnotationTargetsAreIndependentFromSourceReports() throws {
        let session = try session()
        XCTAssertTrue(session.allowsTarget("runway-09"))
        XCTAssertTrue(session.allowsTarget("parallel-taxiway"))
        XCTAssertFalse(session.allowsTarget("west-apron-lane"))
        XCTAssertThrowsError(try session.selectTarget("west-apron-lane"))
        try session.seek(625)
        try session.selectTarget("runway-09")
        let runway = try session.saveNote("Runway reminder")
        XCTAssertEqual(try session.ask("What did I write?").noteId, runway.id)

        try session.selectTarget("parallel-taxiway")
        let previousAnswer = try XCTUnwrap(session.currentTurn)
        XCTAssertNil(previousAnswer.noteId)
        XCTAssertFalse(previousAnswer.text.contains(runway.text))
        XCTAssertTrue(session.visibleNotes.isEmpty)
        XCTAssertThrowsError(try session.reopenNote(runway.id))
        XCTAssertEqual(try session.ask("What did I write?").mode, "clarify")
        let taxiway = try session.saveNote("Taxiway reminder")
        let noteAnswer = try session.ask("What did I write?")
        XCTAssertEqual(noteAnswer.provenance, "user-annotation")
        XCTAssertEqual(noteAnswer.noteId, taxiway.id)
        XCTAssertTrue(noteAnswer.reportIds.isEmpty)
        XCTAssertEqual(session.visibleNotes, [taxiway])

        let reportAnswer = try session.ask("Has the restriction lifted?")
        XCTAssertEqual(reportAnswer.reportIds, ["Q015"])
        XCTAssertNil(reportAnswer.noteId)
        XCTAssertFalse(reportAnswer.text.contains(taxiway.text))
        XCTAssertEqual(try session.ask("Notify me when movement is released").mode, "wait")
        session.clearVisibleSelection()
        try session.seek(823)
        XCTAssertEqual(session.currentTurn?.reportIds, ["Q021"])
        XCTAssertEqual(session.currentTurn?.notification, true)
        XCTAssertTrue(session.visibleNotes.isEmpty)

        try session.selectTarget("runway-09")
        try session.reopenNote(runway.id)
        XCTAssertEqual(session.cutoff, 625)
        XCTAssertEqual(try session.ask("What did I write?").noteId, runway.id)

        try session.selectCase("winter_surface_handover")
        XCTAssertFalse(session.allowsTarget("parallel-taxiway"))
        XCTAssertFalse(session.allowsTarget("runway-09"))
        XCTAssertTrue(session.allowsTarget("west-apron-lane"))
        XCTAssertThrowsError(try session.selectTarget("parallel-taxiway"))
        try session.selectTarget("west-apron-lane")
        XCTAssertEqual(try session.saveNote("Snow reminder").targetId, "west-apron-lane")
    }

    func testPointingRequiresFreshContinuousConfidenceAndExplicitSelection() throws {
        let session = try session()
        var hold = PointingHold()
        let runway = "runway-09"
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 0.00))
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 0.15))
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.79, at: 0.31))
        XCTAssertNil(hold.candidateTargetID)
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 0.42))
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 0.54))
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 0.66))
        XCTAssertEqual(hold.observe(targetID: runway, confidence: 0.95, at: 0.78), runway)
        XCTAssertNil(session.targetId)
        XCTAssertThrowsError(try session.saveNote("A hold cannot save a note"))
        XCTAssertNil(hold.readyTarget(at: 1.01))
        XCTAssertNil(hold.observe(targetID: runway, confidence: 0.95, at: 1.01))
        hold.reset()
        XCTAssertNil(hold.candidateTargetID)

        // A direct geometrically matched tap can select without hand samples.
        let point = try XCTUnwrap(WeatherDiagram.targets.first {$0.id == runway}).centre
        try session.selectTarget(XCTUnwrap(WeatherDiagram.target(at: point)).id)
        XCTAssertEqual(session.targetId, runway)
    }

    func testDiagramMappingAndDisjointLaneLabelHit() {
        for t in WeatherDiagram.targets {let p=WeatherDiagram.local(t.centre);let back=WeatherDiagram.normalized(x:p.x,z:p.z);XCTAssertEqual(back.u,t.centre.u,accuracy:1e-9);XCTAssertEqual(back.v,t.centre.v,accuracy:1e-9);XCTAssertTrue(t.contains(back))}
        XCTAssertEqual(WeatherDiagram.target(at:.init(0.30,0.52))?.id,"west-apron-lane")
        XCTAssertNil(WeatherDiagram.target(at:.init(0.410,0.52)))
        XCTAssertNil(WeatherDiagram.target(at:.init(0.5,0.5)))
    }
}
