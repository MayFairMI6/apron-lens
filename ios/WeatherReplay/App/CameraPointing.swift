// SUBSTANTIVE: detect a pointing fingertip in a camera pixel buffer.
import CoreGraphics
import CoreVideo
import ImageIO
import Vision

struct CameraFingertip {
    let rawImagePoint: CGPoint // normalized sensor coordinates, top-left origin
    let confidence: Double
}

enum CameraPointing {
    static func detect(in image: CVPixelBuffer, orientation: CGImagePropertyOrientation) throws -> CameraFingertip? {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        try VNImageRequestHandler(cvPixelBuffer: image, orientation: orientation).perform([request])
        guard let observations = request.results, observations.count == 1 else { return nil }
        let joints = try observations[0].recognizedPoints(.all)
        let width = CGFloat(CVPixelBufferGetWidth(image)), height = CGFloat(CVPixelBufferGetHeight(image))
        func joint(_ name: VNHumanHandPoseObservation.JointName) -> CGPoint? {
            guard let entry = joints[name], entry.confidence >= 0.45 else { return nil }
            let p = rawPoint(entry.location, orientation: orientation)
            return CGPoint(x: p.x * width, y: p.y * height)
        }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x-b.x, a.y-b.y) }
        guard let base = joint(.indexMCP), let middle = joint(.indexPIP),
              let end = joint(.indexDIP), let tip = joint(.indexTip),
              let wrist = joint(.wrist), let tipObservation = joints[.indexTip] else { return nil }
        let length = distance(base,middle) + distance(middle,end) + distance(end,tip)
        guard length > 0, distance(base,tip) >= 0.90 * length,
              distance(wrist,tip) > distance(wrist,middle) else { return nil }
        // Reject an open palm. At least one other finger must fold toward the wrist.
        let others: [(VNHumanHandPoseObservation.JointName,VNHumanHandPoseObservation.JointName)] =
            [(.middleTip,.middlePIP),(.ringTip,.ringPIP),(.littleTip,.littlePIP)]
        let folded = others.contains { tipName, jointName in
            guard let otherTip = joint(tipName), let bend = joint(jointName) else { return false }
            return distance(wrist,otherTip) < distance(wrist,bend) * 1.08
        }
        guard folded else { return nil }
        return CameraFingertip(rawImagePoint: rawPoint(tipObservation.location, orientation: orientation),
                               confidence: Double(tipObservation.confidence))
    }

    // Undo Vision's lower-left coordinates and image rotation. ARFrame's display
    // transform expects unrotated, top-left-origin coordinates for the back camera.
    static func rawPoint(_ p: CGPoint, orientation: CGImagePropertyOrientation) -> CGPoint {
        let x = p.x, y = 1-p.y
        switch orientation {
        case .right: return CGPoint(x:y, y:1-x)
        case .left: return CGPoint(x:1-y, y:x)
        case .down: return CGPoint(x:1-x, y:1-y)
        default: return CGPoint(x:x, y:y)
        }
    }
}
