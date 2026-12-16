// SUBSTANTIVE: image coordinates linked to source-checked fictional scene geometry.
import Foundation
public struct DiagramPoint: Codable, Equatable { public var u,v: Double; public init(_ u: Double,_ v: Double){self.u=u;self.v=v} }
public struct DiagramTarget {
    public let id,title: String
    public let polygon: [DiagramPoint]
    public var labelPolygon: [DiagramPoint] {id == "west-apron-lane" ? [.init(0.28,0.505),.init(0.405,0.505),.init(0.405,0.535),.init(0.28,0.535)] : []}
    public var centre: DiagramPoint { DiagramPoint(polygon.map(\.u).reduce(0,+)/Double(polygon.count),polygon.map(\.v).reduce(0,+)/Double(polygon.count)) }
    public func contains(_ p: DiagramPoint) -> Bool {inside(p,polygon) || (!labelPolygon.isEmpty && inside(p,labelPolygon))}
    private func inside(_ p: DiagramPoint,_ polygon: [DiagramPoint]) -> Bool {
        var inside=false;var j=polygon.count-1
        for i in polygon.indices {let a=polygon[i],b=polygon[j];if (a.v>p.v) != (b.v>p.v), p.u < (b.u-a.u)*(p.v-a.v)/(b.v-a.v)+a.u {inside.toggle()};j=i}
        return inside
    }
}
public enum WeatherDiagram {
    public static let physicalWidth = 0.24
    public static let physicalHeight = 0.16
    // Map extent x[-1000,1000], z[-650,683.333333] metres.
    // The taxiway and west lane polygons are selection subareas of existing pavement.
    public static let targets = [
        DiagramTarget(id:"runway-09",title:"Runway 09",polygon:[.init(0.05,0.795625),.init(0.95,0.795625),.init(0.95,0.829375),.init(0.05,0.829375)]),
        DiagramTarget(id:"parallel-taxiway",title:"Parallel taxiway",polygon:[.init(0.20,0.6695),.init(0.76,0.6695),.init(0.76,0.6845),.init(0.20,0.6845)]),
        DiagramTarget(id:"west-apron-lane",title:"West apron lane",polygon:[.init(0.415,0.51925),.init(0.4875,0.51925),.init(0.4875,0.54325),.init(0.415,0.54325)])]
    public static func target(at point: DiagramPoint) -> DiagramTarget? { targets.first {$0.contains(point)} }
    // ARImageAnchor plane: +X image-right, +Z image-down, Y normal, metres.
    public static func local(_ point: DiagramPoint) -> (x: Double,z: Double) { ((point.u-0.5)*physicalWidth,(point.v-0.5)*physicalHeight) }
    public static func normalized(x:Double,z:Double) -> DiagramPoint { .init(x/physicalWidth+0.5,z/physicalHeight+0.5) }
}
