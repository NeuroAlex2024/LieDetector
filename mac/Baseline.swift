import SwiftUI
import AVFoundation

struct Cue:Decodable {
    let text:String
    let audio:Data
}
struct Evidence:Codable {
    let number:Int,question:String,strategy:String,claim:String,link:String,check:String
    var relation:String {
        ["h1":"В пользу A","h2":"В пользу Б","both":"Обе версии","unclear":"Неясно"][link] ?? "Неясно"
    }
}

struct Repetition {
    var neutral=[Cue](), context=[Cue](), queue=[Cue]()
    var pass=0
    var first=[String:Metrics]()
    var differences=Metrics()
    var comparison=[String]()
    var active:Bool {!queue.isEmpty}
    mutating func begin(seconds:Int)->Bool {
        guard neutral.count==3,seconds>22 else{return false}
        switch pass {
        case 0:queue=neutral
        case 1 where seconds<=116 && context.count==2:
            queue=[neutral[0],context[0],neutral[2],context[1]]
        case 2 where seconds<=58 && context.count==2:
            queue=[neutral[1],context[1],context[0],neutral[2]]
        default:return false
        }
        pass+=1
        return true
    }
    mutating func log(_ signals:Signals,face:Metrics){
        let key=queue[0].text
        guard let start=signals.first,let end=signals.last,end>start else{return}
        var m=signals.summary.merging(face){a,_ in a}
        m["spokenSec"]=end-start
        if signals.pitches.count>=4 {
            let half=signals.pitches.count/2
            let early=signals.pitches.prefix(half).reduce(0,+)/Double(half)
            let late=signals.pitches.suffix(half).reduce(0,+)/Double(half)
            m["pitchSlopeHz"]=late-early
        }
        guard let ref=first[key] else {first[key]=m;return}
        var line=[String]()
        let measures=[("onsetSec","старт","с"),("spokenSec","длина","с"),("pitchHz","тон","Гц"),("pitchSlopeHz","контур","Гц"),("meanDBFS","уровень","дБ"),("yawTravelDegrees","поворот","°")]
        for (k,name,unit) in measures {
            if let a=ref[k],let b=m[k] {
                let delta=b-a
                differences["repeat\(pass).\(comparison.count).delta.\(k)"]=(delta*100).rounded()/100
                line.append(name+" "+String(format:unit=="с" ? "%+.2f":"%+.0f",delta)+" "+unit)
            }
        }
        comparison.append("«\(key)» · "+line.joined(separator:"   "))
    }
}

struct BaselinePanel:View {
    @ObservedObject var game:Game
    var body:some View {
        VStack(spacing:18){
            Text("B A S E L I N E   /   0\(game.repetition.pass)").font(.system(.headline,design:.monospaced)).foregroundStyle(.red)
            ZStack{
                if let camera=game.camera {
                    Mirror(session:camera).overlay{FaceOverlay(trace:game.trace)}.scaleEffect(1.22)
                        .saturation(0.18).overlay(.red.opacity(0.13))
                } else {Optic(tint:.red).frame(height:192)}
                Rectangle().stroke(.red.opacity(0.65),lineWidth:1)
                Rectangle().fill(.red.opacity(0.48)).frame(height:1)
            }.frame(width:410,height:215).clipped()
            Text(game.phase == .recording ? "ПОВТОРИТЕ" : "СЛУШАЙТЕ").font(.system(.caption,design:.monospaced)).tracking(4)
            Text(game.announcing ? "ПОВТОРЯЙТЕ ЗА МНОЙ" : (game.repetition.queue.first?.text.uppercased() ?? "")).font(.system(size:42,weight:.semibold)).tracking(2).lineLimit(1).minimumScaleFactor(0.42)
            Pulse(amplitude:0.1+game.level*0.9,tint:.red)
            Button("Пропустить серию"){game.skipSequence()}.buttonStyle(.plain).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity)
    }
}
