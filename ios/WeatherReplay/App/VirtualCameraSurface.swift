// PROCEDURAL: existing camera viewport displays offline frames only in Simulator.
import SwiftUI
import UIKit
final class VirtualCameraView:UIView {
    let raster=UIImageView()
    var tracker:LiveImageTracker?
    private var loadedName=""
    override init(frame:CGRect){
        super.init(frame:frame);backgroundColor=UIColor(red:0.025,green:0.055,blue:0.08,alpha:1)
        raster.contentMode = .scaleAspectFit;raster.isUserInteractionEnabled=false;addSubview(raster)
        let next=UISwipeGestureRecognizer(target:self,action:#selector(nextSwipe));next.direction = .left;addGestureRecognizer(next)
        let previous=UISwipeGestureRecognizer(target:self,action:#selector(previousSwipe));previous.direction = .right;addGestureRecognizer(previous)
        let hold = UILongPressGestureRecognizer(target:self, action:#selector(point(_:)))
        hold.minimumPressDuration=0.35
        addGestureRecognizer(hold)
        let tap = UITapGestureRecognizer(target:self,action:#selector(tap(_:)))
        tap.require(toFail: hold)
        addGestureRecognizer(tap)
        isAccessibilityElement=false;raster.isAccessibilityElement=true;raster.accessibilityIdentifier="virtual-camera-viewport";raster.accessibilityLabel="Virtual camera"
        raster.accessibilityHint="Swipe left for the next view or right for the previous view. Select a tracked target to attach a note."
        raster.accessibilityTraits=[.image]
        raster.accessibilityCustomActions=[UIAccessibilityCustomAction(name:"Next camera view",target:self,selector:#selector(nextAction)),UIAccessibilityCustomAction(name:"Previous camera view",target:self,selector:#selector(previousAction))]
    }
    required init?(coder:NSCoder){fatalError("init(coder:) is not used")}
    func refresh(){
        guard let tracker=tracker else{return}
        if loadedName != tracker.virtualImageName {
            loadedName=tracker.virtualImageName
            raster.image=Bundle.main.url(forResource:loadedName,withExtension:nil).flatMap{UIImage(contentsOfFile:$0.path)}
        }
        raster.frame=tracker.virtualDisplayRect
        raster.accessibilityValue=tracker.status
    }
    override func layoutSubviews(){super.layoutSubviews();refresh()}
    @objc func point(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            tracker?.placeVirtualFingertip(at: gesture.location(in:self))
        }
    }
    @objc func nextSwipe(){_ = tracker?.stepVirtualCamera(1)}
    @objc func previousSwipe(){_ = tracker?.stepVirtualCamera(-1)}
    @objc func nextAction()->Bool {tracker?.stepVirtualCamera(1) ?? false}
    @objc func previousAction()->Bool {tracker?.stepVirtualCamera(-1) ?? false}
    override func accessibilityIncrement(){nextSwipe()}
    override func accessibilityDecrement(){previousSwipe()}
    @objc func tap(_ gesture:UITapGestureRecognizer){tracker?.tap(gesture.location(in:self))}
}
struct VirtualCameraSurface:UIViewRepresentable {
    @ObservedObject var tracker:LiveImageTracker
    func makeUIView(context:Context)->VirtualCameraView{let view=VirtualCameraView();view.tracker=tracker;return view}
    func updateUIView(_ view:VirtualCameraView,context:Context){view.tracker=tracker;view.refresh()}
}
