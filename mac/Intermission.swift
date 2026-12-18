import SwiftUI

struct Intermission:View {
    let final:Bool
    @State private var start=Date()
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/24.0)) { time in
            let t=max(0,time.date.timeIntervalSince(start))
            VStack(spacing:24) {
                ZStack {
                    Optic().frame(height:190).opacity(0.65+0.3*cos(3*t))
                    Circle().trim(from:0,to:0.23)
                        .stroke(AngularGradient(colors:[amber.opacity(0),amber],center:.center,startAngle:.zero,endAngle:.degrees(83)),lineWidth:3)
                        .frame(width:182,height:182).rotationEffect(.degrees(t*105))
                }
                Text(final ? "ВЫНЕСЕНИЕ ВЕРДИКТА":"АНАЛИЗ ОТВЕТА")
                    .font(.system(size:20,weight:.medium,design:.monospaced)).tracking(4)
                Text(String(format:"%02d:%02d",Int(t)/60,Int(t)%60))
                    .font(.system(size:22,design:.monospaced)).foregroundStyle(amber)
                if t>18 { Text("Ожидаем ответ Astra").foregroundStyle(.secondary) }
            }.frame(maxWidth:.infinity)
        }.onAppear{start=Date()}
    }
}
struct SendArrow:View {
    var send:()->Void
    @State private var hover=false
    var body:some View{
        Button(action:send){
            Image(systemName:"arrow.up.circle").font(.system(size:23,weight:.light))
                .foregroundStyle(hover ? amber : Color.white.opacity(0.42))
                .frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}
        .help("Отправить ответ").accessibilityLabel("Отправить ответ")
    }
}
struct ExpressionBars:View {
    let trace:Trace
    func bar(_ label:String,_ ratio:Double?)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(label).font(.system(size:10,design:.monospaced)).foregroundStyle(.white.opacity(0.8))
            GeometryReader{r in
                Capsule().fill(.white.opacity(0.18)).overlay(alignment:.leading){
                    Capsule().fill(amber).frame(width:r.size.width*min(1,max(0,ratio ?? 0)))
                }
            }.frame(height:3)
        }.opacity(ratio==nil ? 0.35:1)
    }
    var body:some View {
        HStack(spacing:14){
            bar("ГЛАЗА",trace.aperture.map{$0/0.43})
            bar("БРОВИ",trace.brow.map{($0-0.18)/0.64})
            bar("РОТ",trace.mouth.map{$0/0.68})
        }.padding(12).background(.black.opacity(0.72))
    }
}
