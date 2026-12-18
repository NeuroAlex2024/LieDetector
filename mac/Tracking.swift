import SwiftUI
import Vision
@preconcurrency import AVFoundation

typealias Metrics = [String:Double]
struct Trace {
    var contours=[[CGPoint]]()
    var aspect=4.0/3
    var confidence=0.0
    var yaw:Double?
    var aperture:Double?
    var mouth:Double?
    var brow:Double?
    // Rotate into the eye axis before measuring shape, so a head tilt has less effect.
    static func shape(_ points:[CGPoint],_ browPoints:[CGPoint]=[])->(ratio:Double,gap:Double?)? {
        guard points.count>=3,let a=points.min(by:{$0.x<$1.x}),let b=points.max(by:{$0.x<$1.x}) else{return nil}
        let dx=b.x-a.x,dy=b.y-a.y
        let width2=dx*dx+dy*dy
        guard width2>16 else{return nil}
        func height(_ p:CGPoint)->Double {((p.y-a.y)*dx-(p.x-a.x)*dy)/width2}
        let h=points.map(height)
        let gap=browPoints.isEmpty ? nil : abs(browPoints.map(height).reduce(0,+)/Double(browPoints.count)-h.reduce(0,+)/Double(h.count))
        return (h.max()!-h.min()!,gap)
    }
    init(){}
    init(_ face:VNFaceObservation, width:CGFloat,height:CGFloat) {
        aspect=width/height
        guard let land=face.landmarks else{return}
        confidence=Double(face.confidence)
        yaw=face.yaw.map{$0.doubleValue*180/Double.pi}
        let parts=[land.faceContour,land.leftEye,land.rightEye,land.leftEyebrow,land.rightEyebrow,land.nose,land.noseCrest,land.outerLips,land.innerLips,land.medianLine,land.leftPupil,land.rightPupil]
        for (i,part) in parts.enumerated(){
            guard let part else{continue}
            var points=part.pointsInImage(imageSize:CGSize(width:width,height:height)).map{CGPoint(x:1-$0.x/width,y:1-$0.y/height)}
            if [1,2,7,8].contains(i),let first=points.first {points.append(first)}
            contours.append(points)
        }
        let size=CGSize(width:width,height:height)
        let pairs=[(land.leftEye,land.leftEyebrow),(land.rightEye,land.rightEyebrow)]
        let eyes=pairs.compactMap { eye,eyebrow in
            Self.shape(eye?.pointsInImage(imageSize:size) ?? [],eyebrow?.pointsInImage(imageSize:size) ?? [])
        }
        if eyes.count==2 {
            aperture=(eyes[0].ratio+eyes[1].ratio)/2
            if let a=eyes[0].gap,let b=eyes[1].gap {brow=(a+b)/2}
        }
        mouth=Self.shape(land.innerLips?.pointsInImage(imageSize:size) ?? [])?.ratio
    }
}
struct FaceOverlay:View {
    let trace:Trace
    var body:some View {
        Canvas {g,size in
            let w=max(size.width,size.height*trace.aspect), h=w/trace.aspect
            for line in trace.contours {
                var path=Path()
                for (i,p) in line.enumerated(){
                    let v=CGPoint(x:p.x*w+(size.width-w)/2,y:p.y*h+(size.height-h)/2)
                    if i==0 {path.move(to:v)} else {path.addLine(to:v)}
                    g.fill(Path(ellipseIn:CGRect(x:v.x-1.25,y:v.y-1.25,width:2.5,height:2.5)),with:.color(amber))
                }
                g.stroke(path,with:.color(amber.opacity(0.65)),lineWidth:0.9)
            }
        }.allowsHitTesting(false)
    }
}
final class Frames:NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let context=CIContext()
    private let lock=NSLock()
    private var lastTime = -1.0, epoch=0
    private var active=false
    private var first:Data?,change:Data?
    private var initial:Trace?
    private var best = -1.0, firstTime=0.0
    private var count=0, tracked=0, closures=0
    private var closed=false
    private var movement=0.0, lastYaw:Double?
    private var latest=Trace()
    func snapshot()->Trace {lock.lock();defer{lock.unlock()};return latest}
    func begin(){
        lock.lock();defer{lock.unlock()}
        epoch+=1;active=true;first=nil;change=nil;initial=nil
        best = -1;count=0;tracked=0;closures=0;closed=false;movement=0;lastYaw=nil
    }
    func take()->([Data],Metrics){
        lock.lock();defer{lock.unlock()}
        epoch+=1;active=false
        defer{first=nil;change=nil;count=0}
        guard count>0 else{return ([],[:])}
        var m:Metrics=["visionSamples":Double(count),"faceCoveragePct":(100*Double(tracked)/Double(count)).rounded()]
        if tracked>0 {m["estimatedEyeClosures"]=Double(closures)}
        if lastYaw != nil {m["yawTravelDegrees"]=movement.rounded()}
        return ([first,change].compactMap{$0},m)
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sample:CMSampleBuffer,from connection:AVCaptureConnection){
        process(sample)
    }
    func process(_ sample:CMSampleBuffer){
        let t=CMSampleBufferGetPresentationTimeStamp(sample).seconds
        guard t-lastTime>=0.06,let image=CMSampleBufferGetImageBuffer(sample) else{return}
        lastTime=t
        lock.lock();let generation=epoch;lock.unlock()
        let request=VNDetectFaceLandmarksRequest()
        try? VNImageRequestHandler(cvPixelBuffer:image,orientation:.up).perform([request])
        let faces=request.results ?? []
        var current=Trace()
        if faces.count==1 {
            current=Trace(faces[0],width:CGFloat(CVPixelBufferGetWidth(image)),height:CGFloat(CVPixelBufferGetHeight(image)))
        }
        lock.lock();defer{lock.unlock()}
        latest=current
        guard active,generation==epoch else{return}
        count+=1
        guard !current.contours.isEmpty else {lastYaw=nil;closed=false;return}
        tracked+=1
        if let y=current.yaw,let prev=lastYaw {movement+=abs(y-prev)}
        lastYaw=current.yaw
        if let eye=current.aperture {
            if eye<0.14 && !closed {closed=true}
            if eye>0.20 && closed {closures+=1;closed=false}
        }
        let delta=abs((current.yaw ?? 0)-(initial?.yaw ?? 0))/45 + abs((current.aperture ?? 0)-(initial?.aperture ?? 0))*2
        guard first==nil || (t-firstTime>0.45 && delta>best+0.015) else{return}
        guard let jpeg=context.jpegRepresentation(of:CIImage(cvPixelBuffer:image),colorSpace:CGColorSpaceCreateDeviceRGB()) else{return}
        if first==nil {first=jpeg;initial=current;firstTime=t}
        else {change=jpeg;best=delta}
    }
}
