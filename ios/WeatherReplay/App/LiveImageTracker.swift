// SUBSTANTIVE: real camera/image tracking and transform-derived image target taps.
// Device uses ARKit; simulator uses explicitly labelled offline JPEG registration.
// Neither path uses network transport or saves camera frames.
import ARKit
import AVFoundation
import Combine
import ImageIO
import UIKit
import WeatherReplayCore
struct ProjectedWeatherTarget: Identifiable {let id,title:String;let point:CGPoint;let outline:[CGPoint]}
final class LiveImageTracker: NSObject, ObservableObject, ARSessionDelegate {
    let session=ARSession()
    static var virtualCameraEnabled:Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }
    var cameraLabel:String {Self.virtualCameraEnabled ? "Virtual camera · Offline replay":"Live camera · Offline replay"}
    @Published private(set) var virtualImageName=""
    @Published private(set) var virtualDisplayRect=CGRect.zero
    private(set) var virtualFrameIndex=0
    private var virtualManifest:VirtualCameraManifest?
    private var virtualUsableRect=CGRect.zero
    @Published private(set) var status="Point the camera at the 24 × 16 cm diagram"
    @Published private(set) var targets:[ProjectedWeatherTarget]=[]
    @Published private(set) var imageTracked=false
    @Published private(set) var readyPointID: String?
    var allowsTarget: (String) -> Bool = { _ in true }
    private var hold = PointingHold()
    private let visionQueue = DispatchQueue(label: "airfield.vision", qos: .userInitiated)
    private var analyzing = false
    private var epoch = 0
    private var lastAnalyzed = -Double.infinity
    private var mutedTarget: String?
    private var virtualPointerTimer: Timer?
    var onTarget:((String)->Void)?
    var onLoss:(()->Void)?
    private var anchor:ARImageAnchor?
    private var viewport=CGSize.zero
    private var orientation=UIInterfaceOrientation.portrait
    override init(){super.init();session.delegate=self;session.delegateQueue=DispatchQueue.main}
    func start(){
        if Self.virtualCameraEnabled {startVirtualCamera();return}
        guard ARWorldTrackingConfiguration.isSupported else {status="Live camera tracking is unavailable on this device";return}
        switch AVCaptureDevice.authorizationStatus(for:.video){
        case .authorized:run()
        case .notDetermined:AVCaptureDevice.requestAccess(for:.video){[weak self] granted in DispatchQueue.main.async {if granted {self?.run()}else{self?.status="Allow Camera in Settings to locate the diagram"}}}
        default:status="Allow Camera in Settings to locate the diagram"
        }
    }
    private func run(){
        guard let url=Bundle.main.url(forResource:"WeatherApron",withExtension:"png"),let image=UIImage(contentsOfFile:url.path)?.cgImage else {status="The reference diagram is missing from this installation";return}
        guard abs(Double(image.width)/Double(image.height)-1.5)<0.001 else {status="The reference diagram has an invalid size";return}
        let reference=ARReferenceImage(image,orientation:.up,physicalWidth:CGFloat(WeatherDiagram.physicalWidth));reference.name="weather-apron"
        reference.validate {[weak self] error in DispatchQueue.main.async {
            guard let self=self else{return}
            guard error==nil else {self.status="The diagram could not be used for image tracking";return}
            let config=ARWorldTrackingConfiguration();config.detectionImages=[reference];config.maximumNumberOfTrackedImages=1
            config.automaticImageScaleEstimationEnabled=false
            self.anchor=nil;self.invalidate("Looking for the printed diagram");self.session.run(config,options:[.resetTracking,.removeExistingAnchors])
        }}
    }
    func pause(){session.pause();anchor=nil;invalidate(Self.virtualCameraEnabled ? "Virtual camera paused":"Camera paused")}
    func setViewport(_ size:CGSize,orientation:UIInterfaceOrientation){
        if viewport != size || self.orientation != orientation { resetPointing() }
        viewport=size;self.orientation=orientation;if !Self.virtualCameraEnabled {refresh()}}
    private func invalidate(_ message:String){resetPointing();status=message;targets=[];if imageTracked{imageTracked=false;onLoss?()}}
    func session(_ session:ARSession,didAdd anchors:[ARAnchor]){update(anchors)}
    func session(_ session:ARSession,didUpdate anchors:[ARAnchor]){update(anchors)}
    private func update(_ values:[ARAnchor]){if let found=values.compactMap({$0 as? ARImageAnchor}).first(where:{$0.referenceImage.name=="weather-apron"}){anchor=found};refresh()}
    func session(_ session:ARSession,didRemove anchors:[ARAnchor]){if anchors.contains(where:{$0.identifier==anchor?.identifier}){anchor=nil;invalidate("Diagram lost · point the camera at it again")}}
    func session(_ session:ARSession,didUpdate frame:ARFrame){
        refresh(frame)
        if imageTracked { analyzePointing(frame) }
    }
    func sessionWasInterrupted(_ session:ARSession){invalidate("Camera interrupted · return to the diagram")}
    func sessionInterruptionEnded(_ session:ARSession){anchor=nil;start()}
    func session(_ session:ARSession,didFailWithError error:Error){anchor=nil;invalidate("Camera tracking stopped · reopen Live camera")}
    private func trackedFrame(_ source: ARFrame? = nil)->(ARFrame,ARImageAnchor)? {
        guard let frame=source ?? session.currentFrame,case .normal=frame.camera.trackingState,let anchor=anchor,anchor.isTracked,viewport.width>0,viewport.height>0 else{return nil}
        return(frame,anchor)
    }
    private func refresh(_ source: ARFrame? = nil){
        if Self.virtualCameraEnabled {refreshVirtualCamera();return}
        guard let (frame,anchor)=trackedFrame(source) else {invalidate("Point the camera at the diagram · waiting for tracking");return}
        var projected:[ProjectedWeatherTarget]=[]
        for target in WeatherDiagram.targets where allowsTarget(target.id) {
            let local=WeatherDiagram.local(target.centre)
            let world=anchor.transform * SIMD4<Float>(Float(local.x),0,Float(local.z),1)
            let cameraPoint=simd_inverse(frame.camera.transform)*world
            guard cameraPoint.z < -0.01 else{continue}
            let point=frame.camera.projectPoint(SIMD3(world.x,world.y,world.z),orientation:orientation,viewportSize:viewport)
            if CGRect(origin:.zero,size:viewport).contains(point){let outline=target.polygon.map {p -> CGPoint in
                    let local=WeatherDiagram.local(p);let w=anchor.transform*SIMD4<Float>(Float(local.x),0,Float(local.z),1)
                    return frame.camera.projectPoint(SIMD3(w.x,w.y,w.z),orientation:orientation,viewportSize:viewport)
                };projected.append(.init(id:target.id,title:target.title,point:point,outline:outline))}
        }
        guard !projected.isEmpty else{invalidate("Targets outside this view · turn toward the diagram");return}
        imageTracked=true;status="Point near the paper or tap a location";targets=projected
    }
    func target(at screen:CGPoint)->String? {
        if Self.virtualCameraEnabled {
            guard imageTracked,let m=virtualManifest else{return nil}
            return VirtualCameraGeometry.target(at:screen,manifest:m,frame:m.frames[virtualFrameIndex],display:virtualDisplayRect)
        }
        guard let (frame,anchor)=trackedFrame(),CGRect(origin:.zero,size:viewport).contains(screen),imageTracked else{return nil}
        guard let world=frame.camera.unprojectPoint(screen,ontoPlane:anchor.transform,orientation:orientation,viewportSize:viewport) else{return nil}
        let local=simd_inverse(anchor.transform)*SIMD4<Float>(world.x,world.y,world.z,1)
        let point=WeatherDiagram.normalized(x:Double(local.x),z:Double(local.z))
        return WeatherDiagram.target(at:point)?.id
    }
    func tap(_ screen:CGPoint){
        resetPointing()
        if let id=target(at:screen), allowsTarget(id){onTarget?(id)}
    }
    func selectProjected(_ id:String){resetPointing();guard let p=targets.first(where:{$0.id==id}),target(at:p.point)==id else{return};onTarget?(id)}
    func caseChanged() {
        resetPointing()
        refresh()
    }

    func resetPointing() {
        epoch &+= 1
        virtualPointerTimer?.invalidate()
        virtualPointerTimer = nil
        hold.reset()
        mutedTarget = nil
        if readyPointID != nil { readyPointID = nil }
    }

    private func observePoint(_ id: String?, confidence: Double, time: TimeInterval) {
        if mutedTarget != id { mutedTarget = nil }
        let eligible = id.flatMap { allowsTarget($0) && $0 != mutedTarget ? $0 : nil }
        let result = hold.observe(targetID: eligible, confidence: confidence, at: time)
        if readyPointID != result { readyPointID = result }
    }

    func confirmPoint() {
        guard imageTracked, let id = readyPointID,
              hold.readyTarget(at: ProcessInfo.processInfo.systemUptime) == id,
              allowsTarget(id), targets.contains(where: { $0.id == id }) else {
            resetPointing()
            return
        }
        resetPointing()
        mutedTarget = id
        onTarget?(id)
    }

    private func analyzePointing(_ frame: ARFrame) {
        let now = ProcessInfo.processInfo.systemUptime
        if readyPointID != nil && hold.readyTarget(at: now) == nil { readyPointID = nil }
        guard !analyzing, now - lastAnalyzed >= 0.075 else { return }
        let captured = frame.timestamp
        let viewSize = viewport
        let transform = frame.displayTransform(for: orientation, viewportSize: viewSize)
        // Keep the polygons and display transform from the same frame as the hand pixels.
        let shapes = targets
        let generation = epoch
        let exif: CGImagePropertyOrientation
        switch orientation {
        case .landscapeLeft: exif = .up
        case .landscapeRight: exif = .down
        case .portraitUpsideDown: exif = .left
        default: exif = .right
        }
        let buffer = frame.capturedImage
        analyzing = true
        lastAnalyzed = now
        visionQueue.async { [weak self] in
            let finger = try? CameraPointing.detect(in: buffer, orientation: exif)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.analyzing = false
                guard self.epoch == generation, self.imageTracked else { return }
                let age = ProcessInfo.processInfo.systemUptime - captured
                guard age >= 0, age <= 0.2, let finger = finger else {
                    self.observePoint(nil, confidence: 0, time: captured)
                    return
                }
                let uv = finger.rawImagePoint.applying(transform)
                let screen = CGPoint(x: uv.x*viewSize.width, y: uv.y*viewSize.height)
                let id = Self.pointedTarget(at: screen, among: shapes)
                self.observePoint(id, confidence: finger.confidence, time: captured)
            }
        }
    }

    private static func pointedTarget(at p: CGPoint, among shapes: [ProjectedWeatherTarget]) -> String? {
        // Require the tip and a small surrounding area to lie on exactly one visible
        // surface. A point on grass, a border or overlapping shapes proposes nothing.
        let probes = [p, CGPoint(x:p.x-0.65,y:p.y), CGPoint(x:p.x+0.65,y:p.y),
                      CGPoint(x:p.x,y:p.y-0.65), CGPoint(x:p.x,y:p.y+0.65)]
        let matches = shapes.filter { target in
            guard let first = target.outline.first, target.outline.count >= 3 else { return false }
            let path = CGMutablePath()
            path.move(to: first)
            for vertex in target.outline.dropFirst() { path.addLine(to: vertex) }
            path.closeSubpath()
            return probes.allSatisfy { path.contains($0) }
        }
        return matches.count == 1 ? matches[0].id : nil
    }

    // The Simulator supplies a deliberately positioned image-space fingertip.
    // A stationary press places it; another press, view change or tap removes it.
    func placeVirtualFingertip(at screen: CGPoint) {
        resetPointing()
        let rect = virtualDisplayRect
        guard Self.virtualCameraEnabled, imageTracked, rect.contains(screen),
              rect.width > 0, rect.height > 0 else { return }
        let u = (screen.x-rect.minX)/rect.width, v = (screen.y-rect.minY)/rect.height
        let hit = Self.pointedTarget(at: screen, among: targets)
        observePoint(hit, confidence:1, time:ProcessInfo.processInfo.systemUptime)
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self, self.imageTracked else { return }
            let r = self.virtualDisplayRect
            let pt = CGPoint(x:r.minX+u*r.width, y:r.minY+v*r.height)
            self.observePoint(Self.pointedTarget(at: pt, among:self.targets), confidence:1,
                              time:ProcessInfo.processInfo.systemUptime)
        }
        virtualPointerTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func startVirtualCamera(){
        do {
            if virtualManifest==nil {
                guard let url=Bundle.main.url(forResource:"virtual-camera-manifest",withExtension:"json") else{throw ReplayError.invalidDataset}
                virtualManifest=try VirtualCameraManifest.load(Data(contentsOf:url))
            }
            refreshVirtualCamera()
        }catch{virtualImageName="";invalidate("Virtual camera frames are unavailable in this installation")}
    }
    func setVirtualViewport(_ size:CGSize,usable:CGRect){
        if size != viewport { resetPointing() }
        viewport=size;virtualUsableRect=usable;refreshVirtualCamera()
    }
    @discardableResult func stepVirtualCamera(_ direction:Int)->Bool {
        guard Self.virtualCameraEnabled,let m=virtualManifest else{return false}
        let next=max(0,min(m.frames.count-1,virtualFrameIndex+direction))
        guard next != virtualFrameIndex else{return false}
        resetPointing();virtualFrameIndex=next;refreshVirtualCamera();return true
    }
    private func refreshVirtualCamera(){
        guard Self.virtualCameraEnabled,let m=virtualManifest else{return}
        let frame=m.frames[virtualFrameIndex]
        guard let url=Bundle.main.url(forResource:frame.imageFilename,withExtension:nil),UIImage(contentsOfFile:url.path) != nil else {virtualImageName="";invalidate("Virtual camera frame is missing");return}
        virtualImageName=frame.imageFilename
        virtualDisplayRect=VirtualCameraGeometry.fit(frame:frame,inside:virtualUsableRect)
        guard frame.registration != nil else{invalidate("Virtual camera · diagram lost · swipe left to reacquire");return}
        var projected:[ProjectedWeatherTarget]=[]
        for target in WeatherDiagram.targets where allowsTarget(target.id) {
            guard let centre=VirtualCameraGeometry.project(target.centre,manifest:m,frame:frame,display:virtualDisplayRect) else{continue}
            let outline=target.polygon.compactMap{VirtualCameraGeometry.project($0,manifest:m,frame:frame,display:virtualDisplayRect)}
            projected.append(.init(id:target.id,title:target.title,point:centre,outline:outline))
        }
        guard !projected.isEmpty else{invalidate("Virtual camera · targets outside this view");return}
        imageTracked=true;targets=projected;status="Virtual camera · \(frame.id) · hold to point, tap to select"
    }

}
