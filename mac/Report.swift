import SwiftUI

struct RoundReport:View {
    @ObservedObject var game:Game
    @Environment(\.dismiss) var dismiss
    @State private var tab:Int
    @State private var actual:Int = -1
    @State private var mode="truth"
    @State private var marked=Set<Int>()
    @State private var detail=""
    init(game:Game,mapFirst:Bool){
        self.game=game
        _tab=State(initialValue:mapFirst ? 1:0)
    }
    var facts:[Evidence] {game.frozen?.ledger ?? []}
    var isQuestion:Bool {game.frozen?.kind=="question"}
    func block(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(label).font(.headline).foregroundStyle(amber)
            Text(value).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder var reveal:some View {
        if let result=game.analysis {
            block(result.title,result.why)
            block("Какой вопрос стоило задать",result.missed)
            block("Что проверить в следующей версии",result.change)
        } else if game.reviewing {
            Intermission(final:false)
        } else {
            Text("Как было на самом деле?").font(.title2)
            Picker("Ответ",selection:$actual){
                Text(isQuestion ? "Да":"Утверждение верно").tag(1)
                Text(isQuestion ? "Нет":"Утверждение неверно").tag(0)
            }.labelsHidden().pickerStyle(.segmented)
            Text("Как вы отвечали во время допроса?").font(.headline)
            Picker("Рассказ",selection:$mode){
                Text("Честно").tag("truth")
                Text("Частично лгал").tag("partial")
                Text("Всё выдумал").tag("fiction")
            }.labelsHidden().pickerStyle(.segmented)
            if mode=="partial" {
                Text("Отметьте ответы с выдуманными деталями.").foregroundStyle(.secondary)
                ForEach(facts,id:\.number){fact in
                    Toggle("№\(fact.number)   "+fact.claim,isOn:Binding(get:{marked.contains(fact.number)},set:{on in
                        if on {marked.insert(fact.number)} else {marked.remove(fact.number)}
                    })).tint(amber)
                }
            }
            TextField("Что именно было иначе? Необязательно",text:$detail,axis:.vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
            Text("Самоотчёт уйдёт Astra для разбора. Изменить вердикт он не может. Итог и разбор останутся в локальном архиве.").font(.callout).foregroundStyle(.secondary)
            if !game.reviewError.isEmpty {Text(game.reviewError).foregroundStyle(.orange)}
            Button("Разобрать результат"){
                game.disclose(Disclosure(mode:mode,actual:actual==1,answers:mode=="partial" ? marked.sorted():[],correction:String(detail.prefix(600))))
            }.buttonStyle(.borderedProminent).tint(amber).disabled(actual<0 || (mode=="partial" && marked.isEmpty && detail.isEmpty))
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text("Разбор раунда").font(.title)
                Spacer()
                Button("Закрыть"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text(game.topic).font(.headline).lineLimit(3)
            Text("Прогноз до раскрытия   /   "+game.verdict+"   ·   \(game.confidence)%").foregroundStyle(amber)
            Picker("Раздел",selection:$tab){
                Text("Результат").tag(0)
                Text("Карта фактов").tag(1)
                Text("Baseline").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
                VStack(alignment:.leading,spacing:16){
                    if tab==0 {reveal}
                    else if tab==1 {
                        block("А",game.frozen?.h1 ?? "—")
                        block("Б",game.frozen?.h2 ?? "—")
                        Text("Карта отражает слова игрока. Совместимость с версией не доказывает её.").foregroundStyle(.secondary)
                        ForEach(facts,id:\.number){f in
                            Divider()
                            block("№\(f.number)   /   "+f.strategy+"   /   "+f.relation,f.question)
                            Text(f.claim).textSelection(.enabled)
                            if !f.check.isEmpty {Text(f.check).foregroundStyle(.secondary)}
                        }
                        Divider()
                        block("Альтернативное объяснение",game.frozen?.counter ?? "—")
                        block("Противоречия",game.conflicts.isEmpty ? "Явных противоречий нет.":game.conflicts.joined(separator:"\n"))
                    }else{
                        block("Серий проведено · \(game.repetition.pass)","Сравнение с первым произнесением той же фразы. Повторения не входят в карту фактов. Изменения могут быть вызваны темпом игры.")
                        if game.repetition.comparison.isEmpty {Text("Нет пар для сравнения.")}
                        ForEach(game.repetition.comparison.indices,id:\.self){i in
                            Divider()
                            Text(game.repetition.comparison[i]).font(.system(.body,design:.monospaced))
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(6)
            }.id(tab)
        }.padding(28).frame(width:700,height:590).background(ink).preferredColorScheme(.dark)
    }
}
