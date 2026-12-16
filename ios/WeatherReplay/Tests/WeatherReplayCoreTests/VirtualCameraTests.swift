// PROCEDURAL: round-trip and loss checks against the actual pixel-estimated manifest.
import XCTest
import CoreGraphics
@testable import WeatherReplayCore
final class VirtualCameraTests:XCTestCase {
    func manifest()throws->VirtualCameraManifest {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try VirtualCameraManifest.load(Data(contentsOf:root.appendingPathComponent("Resources/virtual-camera-manifest.json")))
    }
    func testActualFramesRoundTripAndStableLetterbox()throws {
        let m=try manifest(),area=CGRect(x:8,y:160,width:386,height:420)
        XCTAssertEqual(m.frames.map(\.id),["front","tilt","near","partial-cover","away","reacquire"])
        let fit=VirtualCameraGeometry.fit(frame:m.frames[0],inside:area)
        for frame in m.frames {
            let display=VirtualCameraGeometry.fit(frame:frame,inside:area);XCTAssertEqual(display,fit)
            XCTAssertNil(VirtualCameraGeometry.target(at:.init(x:0,y:0),manifest:m,frame:frame,display:display))
            for target in WeatherDiagram.targets {
                let projected=VirtualCameraGeometry.project(target.centre,manifest:m,frame:frame,display:display)
                if frame.id=="away" {XCTAssertNil(projected);XCTAssertNil(VirtualCameraGeometry.target(at:display.origin,manifest:m,frame:frame,display:display))}
                else {let point=try XCTUnwrap(projected);XCTAssertEqual(VirtualCameraGeometry.target(at:point,manifest:m,frame:frame,display:display),target.id)}
            }
        }
        let target=WeatherDiagram.targets[0]
        XCTAssertNotEqual(VirtualCameraGeometry.project(target.centre,manifest:m,frame:m.frames[0],display:fit),VirtualCameraGeometry.project(target.centre,manifest:m,frame:m.frames[1],display:fit))
    }
    func testInvalidRegistrationRejected(){
        XCTAssertNil(ProjectiveMap([1,0,0,0,0,0,0,0,1]))
        XCTAssertNil(ProjectiveMap([Double.nan,0,0,0,1,0,0,0,1]))
        XCTAssertNil(ProjectiveMap([1,2]))
    }

    func testPointingRejectsSwitchesAndLossAcrossRegisteredCameraViews() throws {
        let manifest = try manifest()
        let front = try XCTUnwrap(manifest.frames.first {$0.id == "front"})
        let tilt = try XCTUnwrap(manifest.frames.first {$0.id == "tilt"})
        let away = try XCTUnwrap(manifest.frames.first {$0.id == "away"})
        let reacquired = try XCTUnwrap(manifest.frames.first {$0.id == "reacquire"})
        let area = CGRect(x: 8, y: 160, width: 386, height: 420)
        let display = VirtualCameraGeometry.fit(frame: front, inside: area)
        let runway = try XCTUnwrap(WeatherDiagram.targets.first {$0.id == "runway-09"})
        let taxiway = try XCTUnwrap(WeatherDiagram.targets.first {$0.id == "parallel-taxiway"})

        func screen(_ diagramPoint: DiagramPoint, on frame: VirtualCameraFrame) throws -> CGPoint {
            try XCTUnwrap(VirtualCameraGeometry.project(diagramPoint, manifest: manifest, frame: frame, display: display))
        }

        func hit(_ point: CGPoint, in frame: VirtualCameraFrame) -> String? {
            VirtualCameraGeometry.target(at: point, manifest: manifest, frame: frame, display: display)
        }

        let runwayOnFront = try screen(runway.centre, on: front)
        let taxiwayOnFront = try screen(taxiway.centre, on: front)
        let taxiwayOnTilt = try screen(taxiway.centre, on: tilt)
        let taxiwayReacquired = try screen(taxiway.centre, on: reacquired)
        let gapOnTilt = try screen(.init(0.50, 0.74), on: tilt)
        XCTAssertEqual(hit(runwayOnFront, in: front), runway.id)
        XCTAssertEqual(hit(taxiwayOnFront, in: front), taxiway.id)
        XCTAssertEqual(hit(taxiwayOnTilt, in: tilt), taxiway.id)
        XCTAssertNil(hit(gapOnTilt, in: tilt))
        XCTAssertNil(hit(taxiwayOnTilt, in: away))
        XCTAssertEqual(hit(taxiwayReacquired, in: reacquired), taxiway.id)

        var hold = PointingHold()
        XCTAssertNil(hold.observe(targetID: hit(runwayOnFront, in: front), confidence: 0.99, at: 0.00))
        XCTAssertNil(hold.observe(targetID: hit(runwayOnFront, in: front), confidence: 0.99, at: 0.12))
        XCTAssertNil(hold.observe(targetID: hit(taxiwayOnFront, in: front), confidence: 0.99, at: 0.24))
        XCTAssertNil(hold.observe(targetID: hit(taxiwayOnTilt, in: tilt), confidence: 0.99, at: 0.36))
        XCTAssertNil(hold.observe(targetID: hit(taxiwayOnTilt, in: tilt), confidence: 0.99, at: 0.48))
        XCTAssertEqual(hold.observe(targetID: hit(taxiwayOnTilt, in: tilt), confidence: 0.99, at: 0.60), taxiway.id)
        XCTAssertNil(hold.observe(targetID: hit(taxiwayOnTilt, in: away), confidence: 0.99, at: 0.72))
        XCTAssertNil(hold.readyTarget(at: 0.72))
        XCTAssertNil(hold.observe(targetID: hit(taxiwayReacquired, in: reacquired), confidence: 0.99, at: 0.84))
        XCTAssertNil(hold.readyTarget(at: 0.84))
    }
}
