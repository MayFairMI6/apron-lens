// SUBSTANTIVE: offline received-prefix data contract, preserving exported source facts.
import Foundation
public enum JSONValue: Codable, Equatable {
    case object([String: JSONValue]), array([JSONValue]), string(String), number(Double), bool(Bool), null
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .object(let v): try c.encode(v);case .array(let v): try c.encode(v);case .string(let v):try c.encode(v);case .number(let v):try c.encode(v);case .bool(let v):try c.encode(v);case .null:try c.encodeNil() }
    }
}
public struct ReplayFact: Codable, Equatable { public let property: String;public let value: String }
public struct ReplayReport: Codable, Equatable {
    public let id, aircraftId, flightInstance, source, message: String
    public let eventTime, receiptTime: Double
    public let facts: [ReplayFact]
}
public struct ReplayAircraft: Codable { public let id, flightInstance: String }
public struct FrozenForecast: Codable { public let cutoff: Double;public let payload: JSONValue }
public struct ReplayCase: Codable {
    public let id,title: String
    public let duration: Double
    public let defaultAircraftId: String
    public let scenarioHash: String?
    public let aircraft: [ReplayAircraft]
    public let reports: [ReplayReport]
    public let forecasts: [FrozenForecast]
    public var memoryKey: String { id + "/" + (scenarioHash ?? "bundle-v1") }
}
public struct ReplayDataset: Codable {
    public let schemaVersion: Int
    public let cases: [ReplayCase]
    public static func load(_ data: Data) throws -> ReplayDataset {
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.schemaVersion == 1, !value.cases.isEmpty, Set(value.cases.map(\.id)).count == value.cases.count else { throw ReplayError.invalidDataset }
        for item in value.cases {
            guard item.duration.isFinite, item.duration > 0, item.aircraft.contains(where: {$0.id == item.defaultAircraftId}), Set(item.reports.map(\.id)).count == item.reports.count,
                  item.reports.allSatisfy({r in r.eventTime.isFinite && r.receiptTime.isFinite && r.receiptTime >= 0 && r.eventTime <= r.receiptTime && r.receiptTime <= item.duration && item.aircraft.contains(where: {a in a.id == r.aircraftId})}),
                  item.forecasts.allSatisfy({$0.cutoff.isFinite && $0.cutoff >= 0 && $0.cutoff <= item.duration}) else { throw ReplayError.invalidDataset }
        }
        return value
    }
}
public enum ReplayError: Error { case invalidDataset, invalidTarget, unavailableNote, emptyText, invalidAircraft, invalidTime }
