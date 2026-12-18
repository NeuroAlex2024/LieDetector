import Foundation

struct Signals {
    var pitches=[Double](), volumes=[Double]()
    var first:Double?,last:Double?
    var pauses=0, bursts=0
    var prev=0.0, duration=0.0
    // Normalized autocorrelation at 6 kHz after averaging blocks of four samples.
    static func pitch(_ pcm:Data)->Double? {
        var x=[Double]()
        pcm.withUnsafeBytes {buf in
            let a=buf.bindMemory(to:Int16.self)
            for i in stride(from:0,to:a.count-3,by:4) {
                let b=Double(a[i])+Double(a[i+1])
                x.append(b+Double(a[i+2])+Double(a[i+3]))
            }
        }
        guard x.count>=250 else{return nil}
        let avg=x.reduce(0,+)/Double(x.count)
        for i in x.indices {x[i]-=avg}
        var correlations=[Double](repeating:0,count:88)
        for lag in 14...87 {
            var a=0.0,b=0.0,c=0.0
            for i in lag..<x.count {
                let u=x[i],v=x[i-lag]
                a+=u*u;b+=v*v;c+=u*v
            }
            correlations[lag]=c/sqrt(max(1,a*b))
        }
        let threshold=max(0.57,0.9*(correlations.max() ?? 0))
        for lag in 15...86 where correlations[lag]>=threshold && correlations[lag]>=correlations[lag-1] && correlations[lag]>correlations[lag+1] {
            return 6000/Double(lag)
        }
        return nil
    }
    mutating func add(_ t:Double,_ rms:Double,_ hz:Double?){
        duration=t
        defer{prev=rms}
        guard rms>0.005 else{return}
        if first==nil {first=t}
        if let last,t-last>0.45 {pauses+=1}
        if rms>prev*1.5 {bursts+=1}
        last=t
        volumes.append(20*log10(rms))
        if let hz {pitches.append(hz)}
    }
    var summary:Metrics {
        var result:Metrics=["durationSec":duration,"pauseCount":Double(pauses)]
        if let first,let last {
            result["onsetSec"]=first
            if last-first>0.5 {result["energyBurstsPerSec"]=Double(bursts)/(last-first)}
        }
        if !volumes.isEmpty {result["meanDBFS"]=volumes.reduce(0,+)/Double(volumes.count)}
        if !pitches.isEmpty {
            let sorted=pitches.sorted()
            result["pitchHz"]=sorted[sorted.count/2]
            result["pitchSpanHz"]=sorted[sorted.count*9/10]-sorted[sorted.count/10]
        }
        return result.mapValues{($0*100).rounded()/100}
    }
    static func baseline(_ rows:[Metrics])->Metrics {
        var m=Metrics()
        for key in Set(rows.flatMap{$0.keys}) {
            let v=rows.compactMap{$0[key]}
            m[key]=(100*v.reduce(0,+)/Double(v.count)).rounded()/100
        }
        return m
    }
}
