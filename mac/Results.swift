import Foundation
struct Disclosure:Codable {
    let mode:String,actual:Bool,answers:[Int],correction:String
    func outcome(_ prediction:String)->String {
        guard ["truth","lie","yes","no"].contains(prediction) else{return "unknown"}
        return (["truth","yes"].contains(prediction)==actual) ? "hit":"miss"
    }
}
struct Assessment:Codable {
    let mode:String,actual:Bool,answers:[Int],outcome:String,why:String,missed:String,change:String
    var title:String {["hit":"Astra угадала","miss":"Astra ошиблась"][outcome] ?? "Astra воздержалась"}
}
