// SUBSTANTIVE: bounded offline mirror of backend/weather_handoff.py, using only
// the received prefix and frozen exported forecasts. No language model or network.
import Foundation
public struct WeatherNote: Identifiable, Equatable {
    public let id,caseKey,aircraftId,flightInstance,targetId,text: String
    public let cutoff: Double
}
public struct WeatherTurn: Equatable {
    public var mode,text: String
    public var reportIds: [String] = []
    public var noteId: String? = nil
    public var notification = false
    public var provenance = "received-report"
}
private struct WeatherThread {
    let cutoff: Double
    let aircraftId,flightInstance,targetId,intent: String
    let topic,noteId: String?
    let pendingNotify: Bool
}
public final class WeatherSession {
    public let dataset: ReplayDataset
    public private(set) var scenario: ReplayCase
    public private(set) var cutoff: Double = 0
    public private(set) var aircraftId: String
    public private(set) var targetId: String?
    public private(set) var activeNoteId: String?
    public private(set) var notes: [WeatherNote] = []
    public private(set) var history: [(cutoff:Double,question:String,turn:WeatherTurn)] = []
    private var thread: WeatherThread?
    public init(dataset: ReplayDataset) {self.dataset=dataset;scenario=dataset.cases[0];aircraftId=scenario.defaultAircraftId}
    public var expectedTarget: String {scenario.id == "weather_runway_queues" ? "runway-09" : "west-apron-lane"}
    public func allowsTarget(_ id: String) -> Bool {
        id == expectedTarget || (scenario.id == "weather_runway_queues" && id == "parallel-taxiway")
    }
    public var flight: String {scenario.aircraft.first {$0.id==aircraftId}?.flightInstance ?? aircraftId}
    public var receivedReports: [ReplayReport] {scenario.reports.filter {$0.receiptTime<=cutoff}.sorted {($0.receiptTime,$0.id)<($1.receiptTime,$1.id)}}
    public var selectedReports: [ReplayReport] {receivedReports.filter {$0.aircraftId==aircraftId}}
    public var eligibleNotes: [WeatherNote] {notes.filter {$0.caseKey==scenario.memoryKey && $0.aircraftId==aircraftId && $0.cutoff<=cutoff}}
    public var visibleNotes: [WeatherNote] {eligibleNotes.filter {$0.targetId==targetId}}
    public var forecast: FrozenForecast? {scenario.forecasts.first {abs($0.cutoff-cutoff)<0.000001}}
    public func selectCase(_ id:String) throws {
        guard let next=dataset.cases.first(where: {$0.id==id}) else {throw ReplayError.invalidDataset}
        scenario=next;aircraftId=next.defaultAircraftId;cutoff=0;targetId=nil;activeNoteId=nil;thread=nil;history=[]
    }
    public func selectAircraft(_ id:String) throws {
        guard scenario.aircraft.contains(where: {$0.id==id}) else {throw ReplayError.invalidAircraft}
        if aircraftId != id {thread=nil;targetId=nil;activeNoteId=nil;history=[]};aircraftId=id
    }
    public func seek(_ time:Double) throws {
        guard time.isFinite,time>=0,time<=scenario.duration else {throw ReplayError.invalidTime}
        if time<cutoff {thread=nil;history=[];if let id=activeNoteId,notes.first(where: {$0.id==id})!.cutoff>time {activeNoteId=nil}}
        cutoff=time
    }
    public func selectTarget(_ id:String) throws {
        guard allowsTarget(id) else {throw ReplayError.invalidTarget}
        targetId=id
        if !visibleNotes.contains(where: {$0.id==activeNoteId}) {activeNoteId=nil}
    }
    public func clearVisibleSelection(){targetId=nil}
    @discardableResult public func saveNote(_ text:String) throws -> WeatherNote {
        guard let target=targetId,allowsTarget(target) else {throw ReplayError.invalidTarget}
        let clean=text.trimmingCharacters(in:.whitespacesAndNewlines);guard !clean.isEmpty,clean.count<=280 else {throw ReplayError.emptyText}
        let note=WeatherNote(id:UUID().uuidString,caseKey:scenario.memoryKey,aircraftId:aircraftId,flightInstance:flight,targetId:target,text:clean,cutoff:cutoff)
        notes.append(note);activeNoteId=note.id;return note
    }
    public func reopenNote(_ id:String) throws {
        guard let note=visibleNotes.first(where: {$0.id==id}) else {throw ReplayError.unavailableNote}
        try seek(note.cutoff);targetId=note.targetId;activeNoteId=id;thread=nil
    }
    public func handOver(){targetId=nil;thread=nil;history=[]}
    @discardableResult public func ask(_ text:String) throws -> WeatherTurn {
        let clean=text.trimmingCharacters(in:.whitespacesAndNewlines);guard !clean.isEmpty,clean.count<=400 else {throw ReplayError.emptyText}
        let parsed=parse(clean,previous:thread)
        let note=visibleNotes.first {$0.id==activeNoteId}
        // A spatial annotation target never changes the source report's scope.
        let target=(parsed.0=="note" ? targetId : nil) ?? expectedTarget
        thread=WeatherThread(cutoff:cutoff,aircraftId:aircraftId,flightInstance:flight,targetId:target,intent:parsed.0,topic:parsed.1,noteId:note?.id,pendingNotify:parsed.0=="clarify" && (matches(clean.lowercased(),#"\b(when|notify|alert|watch|heads up)\b"#) || thread?.pendingNotify==true))
        let answer=currentTurn!;history.append((cutoff,clean,answer));return answer
    }
    public var currentTurn: WeatherTurn? {
        guard let t=thread,cutoff>=t.cutoff,aircraftId==t.aircraftId else {return nil}
        if t.intent=="clarify" {return WeatherTurn(mode:"clarify",text:"Do you mean the weather restriction, a completed check, or this flight’s separate movement release?")}
        if t.intent=="note" {
            guard targetId==t.targetId else{return WeatherTurn(mode:"clarify",text:"Locate and select the tracked target before reopening its annotation.")}
            guard let note=visibleNotes.last(where: {t.noteId==nil || $0.id==t.noteId}) else {return WeatherTurn(mode:"clarify",text:"Select an annotation available for this flight at this replay time.")}
            return WeatherTurn(mode:"answer",text:"You wrote: “\(note.text)” This is your annotation, not a source report or movement authority.",noteId:note.id,provenance:"user-annotation")
        }
        if t.intent=="forecast" {return forecastTurn()}
        let topic=t.topic ?? "condition", property=["deicing","readiness"].contains(topic) ? "overall_readiness" : "movement_condition"
        var candidates=selectedReports.filter {$0.flightInstance==t.flightInstance && $0.facts.contains {$0.property==property}}
        if topic=="latest" {candidates=selectedReports.filter {$0.flightInstance==t.flightInstance}}
        if topic=="condition" && t.targetId=="runway-09" {candidates=candidates.filter {$0.facts.contains {$0.value.hasPrefix("low-visibility restriction")}}}
        if let needle=["deicing":"de-icing","treatment":"treat","inspection":"inspection"][topic] {candidates=candidates.filter {$0.message.lowercased().contains(needle)}}
        if t.intent=="notify" {candidates=candidates.filter {satisfies($0,topic:topic,flight:t.flightInstance)}}
        guard let report=candidates.max(by:{($0.eventTime,$0.receiptTime,$0.id)<($1.eventTime,$1.receiptTime,$1.id)}) else {
            return WeatherTurn(mode:"wait",text:t.intent=="notify" ? "Watching for a received \(topic) update for \(t.flightInstance). Appearance, estimates and annotations provide no release." : "No received report establishes that status for the selected flight.")
        }
        return WeatherTurn(mode:"answer",text:"\(report.message) Source event \(number(report.eventTime))s; received \(number(report.receiptTime))s. Surface appearance, treatment, inspection and aircraft readiness do not independently authorize movement.",reportIds:[report.id],notification:t.intent=="notify" && report.receiptTime>t.cutoff)
    }
    private func matches(_ text:String,_ pattern:String)->Bool {text.range(of:pattern,options:.regularExpression) != nil}
    private func parse(_ text:String,previous:WeatherThread?)->(String,String?) {
        let v=text.lowercased()
        let regex=try! NSRegularExpression(pattern:#"\btrn\d+\b"#)
        let names=regex.matches(in:v,range:NSRange(v.startIndex...,in:v)).compactMap {Range($0.range,in:v).map {String(v[$0])}}
        if !names.isEmpty && Set(names) != Set([flight.lowercased()]) {return("clarify",nil)}
        if matches(v,#"\b(write|wrote|note|annotation)\b"#){return("note","note")}
        if matches(v,#"\b(forecast|queues?|projection|(?:one |an? )?(?:extra|additional) (?:shared |runway )?(?:opportunity|chance|slot))\b"#){return("forecast","forecast")}
        let watch=matches(v,#"\b(when|notify|alert|watch|heads up)\b"#)
        for (pattern,topic) in [(#"\b(de-?icing|deicing)\b"#,"deicing"),(#"\b(treatment|treated)\b"#,"treatment"),(#"\b(inspect|inspection)\b"#,"inspection"),(#"\b(readiness|ready)\b"#,"readiness"),(#"\b(latest report|latest reported movement|what changed)\b"#,"latest"),(#"\brestrictions?\b"#,"condition"),(#"\b(release|released|move|movement|authorised|authorized)\b"#,"release"),(#"\b(restriction|fog|visibility|lane|snow|hold|held)\b"#,"condition")] {if matches(v,pattern){return(watch || previous?.pendingNotify==true ? "notify":"status",topic)}}
        if ["the runway","runway 09","the lane","west apron lane","yes","any update"].contains(v.trimmingCharacters(in:CharacterSet(charactersIn:" ?.!,"))),let p=previous{return(p.intent,p.topic)}
        return("clarify",nil)
    }
    private func satisfies(_ r:ReplayReport,topic:String,flight:String)->Bool {
        let message=r.message.lowercased(),values=r.facts.map(\.value).joined(separator:" ")
        switch topic {
        case "release":return values.contains("exercise arrival released") || values.contains("exercise departure released") || message.contains("releases "+flight.lowercased())
        case "treatment":return message.contains("treatment is complete")
        case "inspection":return message.contains("passed its inspection")
        case "deicing":return message.contains("de-icing is complete")
        case "readiness":return message.contains("ready for apron movement when released")
        default:return message.contains("restriction has lifted")
        }
    }
    private func number(_ n:Double)->String {String(format:"%g",n)}
    private func forecastTurn()->WeatherTurn {
        guard let forecast=forecast else {return WeatherTurn(mode:"clarify",text:scenario.forecasts.isEmpty ? "The queue forecast belongs to the fog runway case; which received winter report would you like to inspect?":"This offline queue comparison is available only at source time 465 seconds. Revisit that time to inspect its stated assumptions.")}
        guard case .object(let object)=forecast.payload,case .array(let branches)=object["branches"],branches.count==2,case .object(let current)=branches[0],case .object(let alternate)=branches[1] else {return WeatherTurn(mode:"clarify",text:"The bundled forecast is unavailable.")}
        func count(_ branch:[String:JSONValue],_ direction:String)->String {
            guard case .object(let queues)=branch["queues"],case .object(let queue)=queues[direction],case .number(let value)=queue["waitingAtHorizon"] else {return "unknown"};return number(value)
        }
        let ids: [String];if case .array(let values)=current["reportIds"] {ids=values.compactMap {if case .string(let v)=$0{return v};return nil}}else{ids=[]}
        let horizon:Double;if case .number(let v)=current["horizonSeconds"] {horizon=v}else{horizon=420}
        return WeatherTurn(mode:"answer",text:"At \(number(cutoff)) seconds, over \(number(horizon)) seconds, the stated current opportunities project \(count(current,"arrival")) arrivals and \(count(current,"departure")) departures waiting; one additional shared opportunity projects \(count(alternate,"arrival")) arrivals and \(count(alternate,"departure")) departures. These are assumptions, not a movement release.",reportIds:ids,provenance:"computed-forecast")
    }
}
