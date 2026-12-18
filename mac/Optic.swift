import SwiftUI

let amber = Color(red:1,green:0.51,blue:0.23)

struct Optic:View {
    var tint:Color = amber
    var body:some View {
        Canvas { g, size in
            g.translateBy(x:size.width/2,y:size.height/2)
            let scale = size.height / 256
            g.scaleBy(x:scale,y:scale)
            func ring(_ r:CGFloat,_ width:CGFloat,_ alpha:Double){
                g.stroke(Path(ellipseIn:CGRect(x:-r,y:-r,width:2*r,height:2*r)),with:.color(tint.opacity(alpha)),lineWidth:width)
            }
            func line(_ a:CGPoint,_ b:CGPoint,_ width:CGFloat,_ opacity:Double) {
                var path=Path();path.move(to:a);path.addLine(to:b)
                g.stroke(path,with:.color(tint.opacity(opacity)),lineWidth:width)
            }
            for side in [-1.0,1.0] {
                line(.init(x:side*124,y:0),.init(x:side*285,y:0),0.6,0.42)
                for i in 0..<18 {
                    let x=side*Double(136+8*i)
                    line(.init(x:x,y:-3),.init(x:x,y:3),1,0.65-Double(i)*0.03)
                }
            }
            ring(111,0.6,0.42);ring(89,1,0.65);ring(78,0.6,0.6)
            for i in 0..<180 {
                let a=Double(i)*Double.pi/90, c=cos(a), s=sin(a)
                let outer:Double=i%15==0 ? 116:i%5==0 ? 106:101
                line(.init(x:96*c,y:96*s),.init(x:outer*c,y:outer*s),i%15==0 ? 2:1, i%5==0 ? 1:0.45)
                let r=60+11*sin(a*7)*cos(a*13)+4*cos(a*49)
                line(.init(x:35*c,y:35*s),.init(x:r*c,y:r*s),1.2,0.56+0.38*cos(a*17))
            }
            ring(34,2,0.95);ring(29,0.6,0.68)
            g.fill(Path(ellipseIn:CGRect(x:-92,y:-92,width:184,height:184)),with:.radialGradient(Gradient(colors:[tint,tint.opacity(0.25),tint.opacity(0)]),center:.zero,startRadius:1,endRadius:75))
            ring(7,3,1)
        }.accessibilityHidden(true)
    }
}
let ink = Color(red:0.06,green:0.075,blue:0.074)
