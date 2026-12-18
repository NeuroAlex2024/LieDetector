import Foundation
var p=PauseDetector()
for i in 0...100 {precondition(p.update(time:Double(i)/10,rms:0.0007)==nil)}
for i in 101...109 {_=p.update(time:Double(i)/10,rms:0.07)}
precondition(p.update(time:12,rms:0.0)!>2)
precondition(p.update(time:13,rms:0.06)==nil)
precondition(p.update(time:14,rms:0.0)!>2)
p.hold()
precondition(p.update(time:20,rms:0.0)==nil)
for i in 201...209 {_=p.update(time:Double(i)/10,rms:0.07)}
precondition(p.update(time:24.8,rms:0)==0)
print("pause tests OK")
