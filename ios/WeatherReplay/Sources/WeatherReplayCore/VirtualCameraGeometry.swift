// SUBSTANTIVE: projection/taps from pixel-estimated registration, never truth pose.
import Foundation
import CoreGraphics
public struct VirtualCameraFrame: Codable {
    public let id,imageFilename:String
    public let pixelWidth,pixelHeight:Int
    public let homography:[Double]?
    public let tracked:Bool
    public var registration: ProjectiveMap? {guard tracked,let h=homography else{return nil};return ProjectiveMap(h)}
}
public struct VirtualCameraManifest: Codable {
    public let version,sourceWidth,sourceHeight:Int
    public let pixelConvention:String
    public let frames:[VirtualCameraFrame]
    public static func load(_ data:Data)throws->Self {
        let m=try JSONDecoder().decode(Self.self,from:data)
        guard m.version==1,m.sourceWidth>1,m.sourceHeight>1,m.pixelConvention=="pixel-centres-0-to-size-minus-1",!m.frames.isEmpty,
              Set(m.frames.map(\.id)).count==m.frames.count,
              m.frames.allSatisfy({$0.pixelWidth>1 && $0.pixelHeight>1 && $0.imageFilename==($0.imageFilename as NSString).lastPathComponent && (!$0.tracked || $0.registration != nil)}) else{throw ReplayError.invalidDataset}
        return m
    }
}
public struct ProjectiveMap {
    public let coefficients:[Double]
    public init?(_ h:[Double]) {
        guard h.count==9,h.allSatisfy(\.isFinite) else{return nil}
        let d=h[0]*(h[4]*h[8]-h[5]*h[7])-h[1]*(h[3]*h[8]-h[5]*h[6])+h[2]*(h[3]*h[7]-h[4]*h[6])
        guard abs(d)>1e-12 else{return nil};coefficients=h
    }
    public func project(x:Double,y:Double)->(x:Double,y:Double)? {
        let h=coefficients,z=h[6]*x+h[7]*y+h[8]
        guard abs(z)>1e-10 else{return nil}
        let p=((h[0]*x+h[1]*y+h[2])/z,(h[3]*x+h[4]*y+h[5])/z)
        guard p.0.isFinite,p.1.isFinite else{return nil};return p
    }
    public var inverse:ProjectiveMap {
        let h=coefficients
        // Adjugate differs from inverse only by a scalar, irrelevant to homogeneous projection.
        return ProjectiveMap([h[4]*h[8]-h[5]*h[7],h[2]*h[7]-h[1]*h[8],h[1]*h[5]-h[2]*h[4],h[5]*h[6]-h[3]*h[8],h[0]*h[8]-h[2]*h[6],h[2]*h[3]-h[0]*h[5],h[3]*h[7]-h[4]*h[6],h[1]*h[6]-h[0]*h[7],h[0]*h[4]-h[1]*h[3]])!
    }
}
public enum VirtualCameraGeometry {
    public static func fit(frame:VirtualCameraFrame,inside area:CGRect)->CGRect {
        guard area.width>0,area.height>0 else{return .zero}
        let scale=min(area.width/CGFloat(frame.pixelWidth),area.height/CGFloat(frame.pixelHeight))
        let size=CGSize(width:CGFloat(frame.pixelWidth)*scale,height:CGFloat(frame.pixelHeight)*scale)
        return CGRect(x:area.midX-size.width/2,y:area.midY-size.height/2,width:size.width,height:size.height)
    }
    public static func project(_ p:DiagramPoint,manifest:VirtualCameraManifest,frame:VirtualCameraFrame,display:CGRect)->CGPoint? {
        guard display.width>0,let h=frame.registration,let pixel=h.project(x:p.u*Double(manifest.sourceWidth-1),y:p.v*Double(manifest.sourceHeight-1)),pixel.x>=0,pixel.x<Double(frame.pixelWidth),pixel.y>=0,pixel.y<Double(frame.pixelHeight) else{return nil}
        return CGPoint(x:display.minX+(pixel.x+0.5)*display.width/Double(frame.pixelWidth),y:display.minY+(pixel.y+0.5)*display.height/Double(frame.pixelHeight))
    }
    public static func target(at screen:CGPoint,manifest:VirtualCameraManifest,frame:VirtualCameraFrame,display:CGRect)->String? {
        guard display.width>0,display.height>0,display.contains(screen),let h=frame.registration else{return nil}
        let x=(screen.x-display.minX)*Double(frame.pixelWidth)/display.width-0.5
        let y=(screen.y-display.minY)*Double(frame.pixelHeight)/display.height-0.5
        guard let source=h.inverse.project(x:x,y:y) else{return nil}
        let normalized=DiagramPoint(source.x/Double(manifest.sourceWidth-1),source.y/Double(manifest.sourceHeight-1))
        guard normalized.u>=0,normalized.u<=1,normalized.v>=0,normalized.v<=1 else{return nil}
        return WeatherDiagram.target(at:normalized)?.id
    }
}
