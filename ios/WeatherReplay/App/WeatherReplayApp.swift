// PROCEDURAL: approved native camera-first presentation of the offline replay core.
import SwiftUI
import ARKit
import SceneKit
import WeatherReplayCore
@main struct WeatherReplayApp: App {var body:some Scene {WindowGroup {WeatherReplayScreen()}}}
final class PhoneReplayModel: ObservableObject {
    @Published var revision=0
    @Published var error=""
    @Published var noteDraft=""
    @Published var question=""
    @Published var tab="Notes"
    @Published var playing=false
    @Published var selectedTarget:String?
    private var drafts: [String:String] = [:]
    let tracker=LiveImageTracker()
    private(set) var replay:WeatherSession?
    init(){
        do {guard let url=Bundle.main.url(forResource:"WeatherReplay",withExtension:"json") else{throw ReplayError.invalidDataset};replay=WeatherSession(dataset:try ReplayDataset.load(Data(contentsOf:url)))}catch{self.error="The offline replay data could not be opened."}
        tracker.allowsTarget = { [weak self] id in self?.replay?.allowsTarget(id) == true }
        tracker.onTarget={[weak self] id in self?.select(id)}
        tracker.onLoss={[weak self] in self?.lostTarget()}
    }
    func update(){revision+=1}
    func perform(_ action:()throws->Void){do{try action();error=""}catch{self.error="That action is unavailable at this source time. Your text is kept."};update()}
    func select(_ id:String){guard let replay=replay else{return};guard replay.allowsTarget(id) else {error="Switch to the corresponding weather case to inspect this target.";return};perform{
        try replay.selectTarget(id)
        if selectedTarget != id {
            if let previous=selectedTarget {drafts[previous]=noteDraft}
            noteDraft=drafts[id] ?? ""
            selectedTarget=id
        }
    }}
    func lostTarget(){if let id=selectedTarget { drafts[id]=noteDraft };selectedTarget=nil;noteDraft="";replay?.clearVisibleSelection();update()}
    func seek(_ value:Double){guard let replay=replay else{return};playing=false;perform{try replay.seek(value)}}
    func chooseCase(_ id:String){drafts.removeAll();playing=false;selectedTarget=nil;noteDraft="";question="";perform{try replay?.selectCase(id)};tracker.caseChanged()}
    func save(){guard let replay=replay,let id=selectedTarget,tracker.targets.contains(where:{$0.id==id}) else{error="Locate and tap the diagram target before saving.";return};perform{try replay.saveNote(noteDraft);drafts[id]=nil;noteDraft=""}}

    func reopen(_ note:WeatherNote){guard tracker.targets.contains(where:{$0.id==note.targetId}),selectedTarget==note.targetId else {error="Locate and tap the same target before reopening this note.";return};playing=false;perform{try replay?.reopenNote(note.id)}}
    func ask(){perform{_ = try replay?.ask(question)}}
    func tick(){guard playing,let replay=replay else{return};perform{try replay.seek(min(replay.scenario.duration,replay.cutoff+1))};if replay.cutoff>=replay.scenario.duration{playing=false}}
}
struct WeatherReplayScreen: View {
    @StateObject private var model=PhoneReplayModel()
    @Environment(\.scenePhase) private var phase
    var body:some View {
        Group {
            if let replay=model.replay {
                LiveReplayContent(model:model,tracker:model.tracker,replay:replay)
            }else {Text(model.error).padding()}
        }
        .preferredColorScheme(.dark)
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()){_ in model.tick()}
        .onChange(of:phase){value in if value == .active{model.tracker.start()}else{model.playing=false;model.tracker.pause()}}
    }
}
struct LiveReplayContent: View {
    @ObservedObject var model:PhoneReplayModel
    @ObservedObject var tracker:LiveImageTracker
    let replay:WeatherSession
    @FocusState private var editing:Bool
    @State private var headerHeight:CGFloat=150
    @State private var footerHeight:CGFloat=220
    private let navy=Color(red:0.025,green:0.055,blue:0.08)
    var body:some View {
        GeometryReader { geometry in
            ZStack(alignment:.top){
                if LiveImageTracker.virtualCameraEnabled {VirtualCameraSurface(tracker:tracker)}else if ARWorldTrackingConfiguration.isSupported {CameraSurface(tracker:tracker)}else{navy}
                // Overlay targets use full camera-view coordinates; GeometryReader
                // shares the camera UIView's safe-area origin and dimensions.
                ForEach(tracker.targets){target in
                    Path {path in
                        guard let first=target.outline.first else{return};path.move(to:first);for point in target.outline.dropFirst(){path.addLine(to:point)};path.closeSubpath()
                    }.stroke(tracker.readyPointID==target.id || model.selectedTarget==target.id ? Color.teal:Color.white.opacity(0.7),lineWidth:tracker.readyPointID==target.id ? 3:1.5).allowsHitTesting(false)
                    Button {tracker.selectProjected(target.id)} label:{Text(target.title).font(.caption2.weight(.medium)).padding(4).background(navy.opacity(0.65)).clipShape(RoundedRectangle(cornerRadius:3))}
                        .position(x:target.point.x + (target.id=="parallel-taxiway" ? -46 : (target.id=="runway-09" ? 32 : 0)),y:target.point.y + (target.id=="runway-09" ? 17 : -17)).accessibilityLabel("Select \(target.title) on the tracked diagram")
                }
                VStack(spacing:0){
                    header.background(GeometryReader {g in Color.clear.preference(key:CameraHeaderHeight.self,value:g.size.height)})
                    Spacer(minLength:20)
                    VStack(alignment:.leading,spacing:8){
                        HStack {
                            if let id=tracker.readyPointID, let candidate=tracker.targets.first(where:{$0.id==id}) {
                                Button("Confirm "+candidate.title){tracker.confirmPoint()}
                                    .buttonStyle(.bordered).font(.caption)
                                    .accessibilityIdentifier("confirm-pointing")
                            } else {
                                Text(tracker.status).font(.caption).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth:.infinity,minHeight:30,alignment:.leading)
                        if !model.error.isEmpty{Text(model.error).font(.caption).foregroundStyle(.yellow)}
                        Picker("Review panel",selection:$model.tab){ForEach(["Notes","Reports","Ask"],id:\.self){Text($0)}}.pickerStyle(.segmented)
                        ScrollView {panel.padding(.bottom,6)}.frame(maxHeight:editing ? geometry.size.height*0.40:geometry.size.height*0.18)
                    }.padding(12).background(navy.opacity(0.96)).clipShape(RoundedRectangle(cornerRadius:18)).padding(10).background(GeometryReader {g in Color.clear.preference(key:CameraFooterHeight.self,value:g.size.height)})
                }
            }.background(navy)
            .onAppear{updateVirtualArea(geometry.size);tracker.start()}
            .onChange(of:geometry.size){size in updateVirtualArea(size)}
            .onPreferenceChange(CameraHeaderHeight.self){height in headerHeight=height;updateVirtualArea(geometry.size)}
            .onPreferenceChange(CameraFooterHeight.self){height in footerHeight=height;updateVirtualArea(geometry.size)}
            .onChange(of:tracker.targets.map(\.id)){ids in if let selected=model.selectedTarget,!ids.contains(selected){model.lostTarget()}}
        }
    }
    private func updateVirtualArea(_ size:CGSize){
        guard LiveImageTracker.virtualCameraEnabled else{return}
        let area=CGRect(x:8,y:headerHeight+8,width:max(0,size.width-16),height:max(0,size.height-headerHeight-footerHeight-16))
        tracker.setVirtualViewport(size,usable:area)
    }
    private var header:some View {
        VStack(alignment:.leading,spacing:6){
            HStack {Text("AIRFIELDLENS").font(.caption.weight(.semibold));Spacer();Text(tracker.cameraLabel).font(.caption)}
            Picker("Weather case",selection:Binding(get:{replay.scenario.id},set:{model.chooseCase($0)})) {
                ForEach(replay.dataset.cases,id:\.id){Text($0.id=="weather_runway_queues" ? "Fog · Runway 09":"Snow · West apron lane").tag($0.id)}
            }.pickerStyle(.segmented)
            HStack {
                Button(model.playing ? "Pause":"Play"){model.playing.toggle()}.buttonStyle(.bordered)
                Text("Source \(Int(replay.cutoff)) s").font(.callout.monospacedDigit())
                Slider(value:Binding(get:{replay.cutoff},set:{model.seek($0.rounded())}),in:0...replay.scenario.duration,step:1).accessibilityLabel("Source time in seconds")
            }
            ScrollView(.horizontal,showsIndicators:false){HStack {
                ForEach(replay.scenario.id=="weather_runway_queues" ? [465,625,750,823,827]:[128,230,291,331,409],id:\.self){time in
                    Button("\(time)s"){model.seek(Double(time))}.buttonStyle(.bordered).font(.caption)
                }
            }}
        }.padding(12).background(navy.opacity(0.94))
    }
    @ViewBuilder private var panel:some View {
        switch model.tab {
        case "Notes":
            VStack(alignment:.leading,spacing:8){
                if let selected=model.selectedTarget,tracker.targets.contains(where:{$0.id==selected}) {
                    Text((tracker.targets.first(where:{$0.id==selected})?.title ?? selected)+" · anchored").font(.headline)
                    TextField("Write a reminder about this location",text:$model.noteDraft,axis:.vertical).lineLimit(2...4).textFieldStyle(.roundedBorder).focused($editing).accessibilityLabel("Your location note")
                    HStack {Button("Save note"){editing=false;model.save()}.buttonStyle(.borderedProminent);Button("Ask about note"){editing=false;model.tab="Ask";model.question="What did I write?";model.ask()}.buttonStyle(.bordered).disabled(replay.visibleNotes.isEmpty)}
                    ForEach(replay.visibleNotes){note in
                        VStack(alignment:.leading){Text(note.text);Text("Your annotation · source \(Int(note.cutoff)) s").font(.caption).foregroundStyle(.secondary);Button("Reopen at saved time"){model.reopen(note)}}.padding(8).background(.white.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius:8))
                    }
                }else {Text("Select a location to write a note or recover one saved there.").font(.callout)}
            }
        case "Reports":
            VStack(alignment:.leading,spacing:10){
                Text("\(replay.flight) · received by \(Int(replay.cutoff)) s").font(.headline)
                if replay.selectedReports.isEmpty{Text("No report has been received for this flight yet.")}
                ForEach(replay.selectedReports.reversed(),id:\.id){report in
                    VStack(alignment:.leading,spacing:3){Text(report.message);Text("\(report.id) · event \(Int(report.eventTime)) s · received \(Int(report.receiptTime)) s").font(.caption).foregroundStyle(.secondary)}
                }
            }
        default:
            VStack(alignment:.leading,spacing:8){
                TextField("Ask about a report, note, or movement release",text:$model.question,axis:.vertical).lineLimit(1...3).textFieldStyle(.roundedBorder).focused($editing).accessibilityLabel("Question about the selected flight")
                HStack{Button("Send"){editing=false;model.ask()}.buttonStyle(.borderedProminent);Text(replay.flight).font(.caption)}
                if let turn=replay.currentTurn {
                    Text(turn.mode.capitalized+(turn.notification ? " · new report":"")).font(.headline)
                    Text(turn.provenance=="user-annotation" && model.selectedTarget==nil ? "Locate and select the tracked target to reopen its annotation.":turn.text)
                    if !turn.reportIds.isEmpty{Text("Sources: "+turn.reportIds.joined(separator:", ")).font(.caption).foregroundStyle(.secondary)}
                    Text(turn.provenance=="user-annotation" ? "Your note, not a report":turn.provenance=="computed-forecast" ? "Frozen offline forecast · stated assumptions":"Received-report control").font(.caption).foregroundStyle(.secondary)
                }else {Text("Ask a specific question. A surface appearance or your note cannot authorize movement.").font(.caption)}
            }
        }
    }
}
final class DiagramCameraView: ARSCNView {
    var tracker:LiveImageTracker?
    override func layoutSubviews(){super.layoutSubviews();tracker?.setViewport(bounds.size,orientation:window?.windowScene?.interfaceOrientation ?? .portrait)}
    @objc func tapped(_ gesture:UITapGestureRecognizer){tracker?.tap(gesture.location(in:self))}
}
struct CameraSurface: UIViewRepresentable {
    let tracker:LiveImageTracker
    func makeUIView(context:Context)->DiagramCameraView {
        let view=DiagramCameraView(frame:.zero);view.tracker=tracker;view.session=tracker.session;view.automaticallyUpdatesLighting=true
        view.addGestureRecognizer(UITapGestureRecognizer(target:view,action:#selector(DiagramCameraView.tapped(_:))));return view
    }
    func updateUIView(_ view:DiagramCameraView,context:Context){view.tracker=tracker}
}

private struct CameraHeaderHeight:PreferenceKey {static var defaultValue:CGFloat=0;static func reduce(value:inout CGFloat,nextValue:()->CGFloat){value=nextValue()}}
private struct CameraFooterHeight:PreferenceKey {static var defaultValue:CGFloat=0;static func reduce(value:inout CGFloat,nextValue:()->CGFloat){value=nextValue()}}
