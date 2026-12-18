import Foundation
import CoreMedia
import CoreVideo
import AVFoundation

@main struct Checks {
    static func main() throws {
        for freq in [90.0,155,220,310] {
            var pcm=Data()
            for i in 0..<1440 {
                var x=Int16(sin(Double(i)*2*Double.pi*freq/24000)*12000)
                withUnsafeBytes(of:&x){pcm.append(contentsOf:$0)}
            }
            guard let f=Signals.pitch(pcm) else{fatalError("No pitch")}
            print(freq,f)
            precondition(abs(f-freq)<freq*0.04)
        }
        precondition(Signals.pitch(Data(count:2880))==nil)
        var s=Signals()
        s.add(0.1,0,nil);s.add(0.3,0.12,160);s.add(1.0,0.03,170)
        precondition(s.summary["onsetSec"]==0.3 && s.pauses==1)
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let a=Archive(file:path)
        for i in 1...31 {a.add(Note(missing:"test",improve:"check",experiment:String(i)))}
        let b=Archive(file:path)
        precondition(b.entries.count==30 && b.entries.first?.experiment=="31")
        b.entries=[];b.save()
        precondition(Archive(file:path).entries.isEmpty)
        try FileManager.default.removeItem(at:path)
        let eye = [CGPoint(x:0,y:0),CGPoint(x:10,y:2),CGPoint(x:20,y:0),CGPoint(x:10,y:-2)]
        let brow = [CGPoint(x:5,y:8),CGPoint(x:15,y:8)]
        let shape=Trace.shape(eye,brow)!
        precondition(abs(shape.ratio-0.2)<0.001 && abs(shape.gap!-0.4)<0.001)
        let tilt=CGAffineTransform(rotationAngle:0.31).scaledBy(x:1.75,y:1.75)
        let rotated=Trace.shape(eye.map{$0.applying(tilt)},brow.map{$0.applying(tilt)})!
        precondition(abs(rotated.ratio-shape.ratio)<0.001 && abs(rotated.gap!-shape.gap!)<0.001)
        precondition(Trace.shape(eye.map{CGPoint(x:$0.x,y:$0.y*2)})!.ratio>shape.ratio)
        let f=Frames()
        f.begin()
        var image:CVPixelBuffer?
        CVPixelBufferCreate(nil,320,240,kCVPixelFormatType_32BGRA,nil,&image)
        var fmt:CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator:nil,imageBuffer:image!,formatDescriptionOut:&fmt)
        var sample:CMSampleBuffer?
        var timing=CMSampleTimingInfo(duration:.invalid,presentationTimeStamp:.zero,decodeTimeStamp:.invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator:nil,imageBuffer:image!,formatDescription:fmt!,sampleTiming:&timing,sampleBufferOut:&sample)
        f.process(sample!)
        let result=f.take()
        precondition(result.0.isEmpty && result.1["faceCoveragePct"]==0)
        print("Analysis, archive and empty-frame checks passed")
    }
}
