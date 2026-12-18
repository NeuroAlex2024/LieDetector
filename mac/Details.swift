import SwiftUI

struct Note:Identifiable,Codable {
    var id=UUID()
    var date=Date()
    var prediction:String?,confidence:Int?,baselinePasses:Int?,analysis:Assessment?
    let missing:String,improve:String,experiment:String
}
final class Archive:ObservableObject {
    @Published var entries=[Note]()
    @Published var issue=""
    let file:URL
    init(file:URL=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("LieDetector/reports.json")){
        self.file=file
        if FileManager.default.fileExists(atPath:file.path){
            do {entries=try JSONDecoder().decode([Note].self,from:Data(contentsOf:file))}
            catch {issue="Не удалось прочитать архив. Новые записи доступны только до закрытия."}
        }
    }
    func save(){
        guard issue.isEmpty else{return}
        do{
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(entries).write(to:file,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        }catch{issue="Не удалось сохранить отчёт на диске."}
    }
    var stats:String {
        let all=entries.compactMap{$0.analysis}
        let partial=all.filter{$0.mode=="partial"}
        func ratio(_ group:[Assessment])->String{
            let n=group.filter{$0.outcome != "unknown"}.count
            return n==0 ? "—":"\(group.filter{$0.outcome=="hit"}.count)/\(n)"
        }
        return "Угадано  "+ratio(all)+"     Частичная ложь  "+ratio(partial)+"     Без вердикта  "+String(all.filter{$0.outcome=="unknown"}.count)
    }
    func export(){
        let panel=NSSavePanel()
        panel.nameFieldStringValue="lie-detector-reports.json"
        if panel.runModal() == .OK,let url=panel.url {
            do {let enc=JSONEncoder();enc.outputFormatting=[.prettyPrinted,.sortedKeys];enc.dateEncodingStrategy = .iso8601
                try enc.encode(entries).write(to:url,options:.atomic)
            }catch{NSAlert(error:error).runModal()}
        }
    }
    func add(_ note:Note){entries.insert(note,at:0);entries=Array(entries.prefix(30));save()}
}
struct Details:View {
    @ObservedObject var archive:Archive
    let reviews:[String], conflicts:[String], reportID:UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var selected:UUID?
    @State private var confirm=false
    var current:Note? {archive.entries.first{$0.id==selected} ?? archive.entries.first}
    func section(_ title:String,_ text:String)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(title).font(.headline).foregroundStyle(amber)
            Text(text).font(.system(size:15)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18){
            HStack{
                Text("Подробнее").font(.title)
                Spacer()
                Button("Экспорт JSON"){archive.export()}
                Button("Готово"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            if !archive.issue.isEmpty {Text(archive.issue).foregroundStyle(.orange)}
            Text(archive.stats).font(.system(.callout,design:.monospaced)).foregroundStyle(amber)
            if let note=current {
                Picker("Отчёт Astra",selection:Binding(get:{current?.id ?? note.id},set:{selected=$0})){
                    ForEach(archive.entries){ e in
                        Text(e.date.formatted(date:.abbreviated,time:.standard)).tag(e.id)
                    }
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:20){
                        if let result=note.analysis {
                            section(result.title,result.why)
                            section("Пропущенный вопрос",result.missed)
                            section("Предложение после раскрытия",result.change)
                            Divider()
                        }
                        section("Каких данных не хватило",note.missing)
                        section("Что изменить",note.improve)
                        section("Как проверить эффект",note.experiment)
                        if !reviews.isEmpty && note.id==reportID {
                            Divider()
                            section("Ответы · только этот раунд",reviews.joined(separator:"\n\n"))
                            section("Противоречия",conflicts.isEmpty ? "Явных противоречий не найдено.":conflicts.joined(separator:"\n"))
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,10)
                }.id(note.id)
                HStack{
                    Text("До 30 раундов на этом Mac. Статистика по самоотчётам.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Удалить отчёт"){confirm=true}.confirmationDialog("Удалить этот отчёт?",isPresented:$confirm){
                        Button("Удалить",role:.destructive){archive.entries.removeAll{$0.id==note.id};archive.save();selected=nil}
                    }
                }
            }else{Text("Первый отчёт появится после завершённого раунда.");Spacer()}
        }.padding(28).frame(width:680,height:570).background(ink).preferredColorScheme(.dark)
    }
}
