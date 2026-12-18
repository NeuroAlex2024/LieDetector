import SwiftUI
@preconcurrency import AVFoundation

let lime = Color(red:0.71,green:0.98,blue:0.54)
struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text:String){ errorDescription=text }
}
struct Reply: Decodable {
    let intro:Cue?,spare:Cue?
    let clips:[Cue]?,ledger:[Evidence]?,kind:String?,h1:String?,h2:String?,counter:String?
    let mistake:String?,missed:String?,change:String?
    let reviews:[String]?, contradictions:[String]?, missing:String?, improve:String?, experiment:String?
    let text:String?, score:Int?, step:Int?, audio:Data?, error:String?, final:Bool?, verdict:String?, confidence:Int?
}
final class Worker {
    let serial=DispatchQueue(label:"lie.interview",qos:.userInitiated)
    let process=Process(), input=Pipe(), output=Pipe()
    init() throws {
        let root=try String(contentsOf: Bundle.main.url(forResource:"root",withExtension:nil)!,encoding:.utf8)
        process.currentDirectoryURL=URL(fileURLWithPath:root)
        process.executableURL=URL(fileURLWithPath:root+"/.venv/bin/python")
        process.arguments=["-u","worker.py"]
        var env=ProcessInfo.processInfo.environment
        env["PATH"]=root+"/bin:/opt/homebrew/bin:/usr/local/bin:"+(env["PATH"] ?? "/usr/bin:/bin")
        process.environment=env
        process.standardInput=input
        process.standardOutput=output
        try process.run()
    }
    func close(){
        if process.isRunning { process.terminate() }
    }
    func call(_ action:String,_ data:Data,_ frames:[Data],_ remaining:Int,_ metrics:Metrics=[:],refresh:Bool=false) throws -> Reply {
        struct Request:Encodable {let action:String, body:Data, frames:[Data], remaining:Int, metrics:Metrics, refresh:Bool}
        var line=try JSONEncoder().encode(Request(action:action,body:data,frames:frames,remaining:remaining,metrics:metrics,refresh:refresh))
        line.append(10)
        try input.fileHandleForWriting.write(contentsOf:line)
        var response=Data()
        while response.last != 10 {
            let part=output.fileHandleForReading.availableData
            if part.isEmpty { throw Failure("Сервис остановился. Проверьте установку Piper и Codex.") }
            response.append(part)
        }
        let r=try JSONDecoder().decode(Reply.self,from:response)
        if let message=r.error { throw Failure(message) }
        return r
    }
}
final class Recorder {
    let engine=AVAudioEngine()
    private var bytes=Data()
    private let lock=NSLock()
    private var active=false
    func start() throws {
        let node=engine.inputNode, format=node.outputFormat(forBus:0)
        guard format.sampleRate>0, format.channelCount>0,
              let target=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:24000,channels:1,interleaved:true),
              let converter=AVAudioConverter(from:format,to:target) else { throw Failure("Микрофон недоступен") }
        active=true
        node.installTap(onBus:0,bufferSize:2048,format:format){ [weak self] buffer,_ in
            guard let self,let pcm=AVAudioPCMBuffer(pcmFormat:target,frameCapacity:AVAudioFrameCount(Double(buffer.frameLength)*24000/format.sampleRate+256)) else{return}
            var used=false
            _=converter.convert(to:pcm,error:nil){ _,status in
                if used {status.pointee = .noDataNow;return nil}
                used=true;status.pointee = .haveData;return buffer
            }
            if let ptr=pcm.int16ChannelData?[0] {
                self.lock.lock()
                self.bytes.append(Data(bytes:ptr,count:Int(pcm.frameLength)*2))
                self.lock.unlock()
            }
        }
        try engine.start()
    }
    func stop(){
        if active {engine.inputNode.removeTap(onBus:0);engine.stop();active=false}
    }
    func pitch()->Double? {
        lock.lock();let pcm=Data(bytes.suffix(2880));lock.unlock()
        return Signals.pitch(pcm)
    }
    func snapshot()->(Double,Double,Double){
        lock.lock();defer{lock.unlock()}
        let peak=bytes.suffix(6000).withUnsafeBytes { p in
            p.bindMemory(to:Int16.self).reduce(0){max($0,abs(Int($1)))}
        }
        let rms=bytes.suffix(4800).withUnsafeBytes { p in
            let a=p.bindMemory(to:Int16.self)
            return sqrt(a.reduce(0.0){$0+Double($1)*Double($1)}/Double(max(1,a.count)))/32768
        }
        return (Double(bytes.count)/48000,Double(peak)/32768,rms)
    }
    func wav() -> Data? {
        stop()
        lock.lock();defer{lock.unlock()}
        let raw=bytes.prefix(45*48000)
        guard raw.count>=12000, raw.withUnsafeBytes({$0.bindMemory(to:Int16.self).contains{abs(Int($0))>100}}) else{return nil}
        var d=Data()
        func s(_ text:String){d.append(contentsOf:text.utf8)}
        func n(_ value:Int){var i=UInt32(value).littleEndian;withUnsafeBytes(of:&i){d.append(contentsOf:$0)}}
        s("RIFF");n(36+raw.count);s("WAVEfmt ");n(16);n(65537);n(24000);n(48000);n(1048578)
        s("data");n(raw.count);d.append(raw)
        return d
    }
}
struct Mirror:NSViewRepresentable {
    let session:AVCaptureSession
    final class Surface:NSView {
        var preview:AVCaptureVideoPreviewLayer!
        override func layout(){super.layout();preview.frame=bounds}
    }
    func makeNSView(context:Context)->Surface{
        let v=Surface();v.wantsLayer=true
        v.preview=AVCaptureVideoPreviewLayer(session:session)
        v.preview.videoGravity = .resizeAspectFill
        v.layer?.addSublayer(v.preview)
        if let c=v.preview.connection,c.isVideoMirroringSupported {c.automaticallyAdjustsVideoMirroring=false;c.isVideoMirrored=true}
        return v
    }
    func updateNSView(_ v:Surface,context:Context){}
}
final class Game:NSObject,ObservableObject,AVAudioPlayerDelegate {
    enum Phase {case setup, permissions, waiting, deciding, speaking, recording, final}
    @Published var phase=Phase.setup
    @Published var topic=""; @Published var mic=false; @Published var video=false; @Published var message=""; @Published var question=""
    @Published var step=0; @Published var score=50; @Published var elapsed=0; @Published var level=0.0
    @Published var camera:AVCaptureSession?
    private var worker:Worker?,player:AVAudioPlayer?,rec:Recorder?,timer:Timer?
    @Published var countdown:Double?
    @Published var verdict=""
    @Published var confidence=0
    @Published var muted=false
    private var music:AVAudioPlayer?
    private var drill:AVAudioPlayer?
    @Published var rapid=true
    var pauseLength:Double {rapid ? 1.3:3}
    private func mix(){
        let volume:Float = muted || repetition.active ? 0 : phase == .recording ? 0.012 : phase == .speaking ? 0.068 : 0.17
        let beat:Float = !muted && repetition.active ? (phase == .recording ? 0.008:0.11) : 0
        drill?.setVolume(beat,fadeDuration:0.075)
        music?.setVolume(volume,fadeDuration:phase == .recording ? 0.08:0.45)
    }
    func toggleMusic(){muted.toggle();mix()}
    private func beginMusic(){
        guard let url=Bundle.main.url(forResource:"Room",withExtension:"m4a") else{return}
        music=try? AVAudioPlayer(contentsOf:url)
        music?.numberOfLoops = -1
        music?.volume=0
        if useBaseline,let track=Bundle.main.url(forResource:"Drill",withExtension:"m4a"){
            drill=try? AVAudioPlayer(contentsOf:track)
            drill?.numberOfLoops = -1
            drill?.volume=0
            drill?.prepareToPlay()
        }
        music?.play()
        mix()
    }
    @Published var revealed=false
    private var silence=PauseDetector()
    func hold() {silence.hold();countdown=nil;message="Жду продолжения"}
    var verdictColor:Color {verdict=="ЛОЖЬ" ? .red:verdict=="ПРАВДА" ? lime:amber}
    @Published var remaining=180
    @Published var asking=false
    private var frames=Frames()
    let archive=Archive()
    @Published var details=false
    var reviews=[String](),conflicts=[String]()
    var reportID:UUID?
    @Published var trace=Trace()
    @Published var hz:Double?
    @Published var volume = -90.0
    @Published var repetition=Repetition()
    @Published var mapFirst=false
    @Published var showingReport=false
    @Published var reviewing=false
    @Published var analysis:Assessment?
    @Published var reviewError=""
    @Published var useBaseline=true
    var frozen:Reply?
    private var pending:Reply?
    private var prepared:Cue?
    private var introduction:Cue?
    @Published var announcing=false
    private var block=0
    private var samples=[Metrics]()
    private var baseline=Metrics()
    private var signals=Signals()
    private var previewTimer:Timer?
    var reading:String {
        let pitch=hz.map{"\(Int($0)) Гц"} ?? "— Гц"
        var parts=[pitch,"\(Int(volume)) дБ", "Паузы  \(signals.pauses)"]
        if let ref=baseline["pitchHz"],let hz,ref>0 {parts.append(String(format:"Тон  %+.0f%%",100*(hz/ref-1)))}
        if video {parts.append(trace.contours.isEmpty ? "Нет захвата":"Лицо  \(Int(trace.confidence*100))%")}
        return parts.joined(separator:"    /    ")
    }
    private var budget=180.0
    private var lastTick=0.0
    private var round=0
    var clock:String {String(format:"%02d:%02d",remaining/60,remaining%60)}
    var color:Color {Color(hue:(1-Double(score)/100)*0.31,saturation:0.75,brightness:1)}
    func tick(){
        let now=ProcessInfo.processInfo.systemUptime
        budget=max(0,budget-(now-lastTick));lastTick=now
        remaining=Int(ceil(budget))
    }
    func permissions(){
        guard !topic.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,topic.count<=240 else {
            message="Введите утверждение до 240 символов.";return
        }
        message="";phase = .permissions
    }
    func allow(_ type:AVMediaType){
        if type == .audio && mic {mic=false;return}
        if type == .video && video {video=false;return}
        let id=round
        asking=true
        Task { @MainActor in
            let granted=await AVCaptureDevice.requestAccess(for:type)
            guard round==id else{return}
            asking=false
            if type == .audio {mic=granted} else {video=granted}
            message=granted ? "" : "Доступ запрещён. Проверьте раздел «Конфиденциальность и безопасность» в настройках macOS."
        }
    }
    private let captureQueue=DispatchQueue(label:"mirror")
    func stopCamera(){
        previewTimer?.invalidate();previewTimer=nil;trace=Trace()
        if let c=camera {camera=nil;captureQueue.async{c.stopRunning()}}
    }
    func reset(_ error:String=""){
        announcing=false;introduction=nil;prepared=nil;block+=1
        repetition=Repetition();frozen=nil;pending=nil;showingReport=false;reviewing=false;analysis=nil;reviewError=""
        reviews=[];conflicts=[];reportID=nil;details=false;samples=[];baseline=[:];signals=Signals();hz=nil;volume = -90
        countdown=nil;revealed=false;music?.stop();music=nil;drill?.stop();drill=nil;round+=1;timer?.invalidate();rec?.stop();rec=nil;player?.stop();player=nil
        worker?.close();worker=nil;stopCamera()
        mic=false;video=false;asking=false;frames=Frames();budget=180;remaining=180;phase = .setup;step=0;message=error;level=0;question="";score=50
    }
    func start(){
        guard mic,phase == .permissions else{return}
        phase = .waiting
        if video {
            guard let device=AVCaptureDevice.default(for:.video),let input=try? AVCaptureDeviceInput(device:device) else{
                video=false;phase = .permissions;message="Камера недоступна. Можно начать без неё.";return
            }
            let session=AVCaptureSession()
            session.sessionPreset = .medium
            guard session.canAddInput(input) else{reset("Не удалось подключить камеру.");return}
            session.addInput(input)
            if video {
                let output=AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames=true
                guard session.canAddOutput(output) else{reset("Не удалось подключить кадры.");return}
                output.setSampleBufferDelegate(frames,queue:captureQueue)
                session.addOutput(output)
                if let connection=output.connection(with:.video),connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring=false
                    connection.isVideoMirrored=false
                }
                previewTimer=Timer.scheduledTimer(withTimeInterval:0.067,repeats:true){[weak self] _ in
                    guard let self else{return}
                    self.trace=self.frames.snapshot()
                }
            }
            camera=session
            captureQueue.async{session.startRunning()}
        }
        do {worker=try Worker();beginMusic();request(useBaseline ? "/prepare":"/start",useBaseline ? Data():Data(topic.utf8))}
        catch {reset(error.localizedDescription)}
    }
    func request(_ action:String,_ data:Data){
        guard let worker else{return}
        countdown=nil;message="";level=0
        let finishing=action=="/finish" || (action=="/answer" && remaining<=5)
        phase = finishing ? .deciding : .waiting
        if finishing {stopCamera()}
        mix()
        let (images,faceMetrics)=frames.take(), seconds=remaining
        var info=action=="/start" ? baseline:Metrics()
        if action=="/answer" {
            info=signals.summary.merging(faceMetrics){a,_ in a}
            if step==1 {for (key,value) in baseline {info["neutral."+key]=value}}
        }
        info.merge(repetition.differences){_,b in b}
        let metrics=info
        let series=useBaseline && !finishing && (action=="/start" || action=="/answer") && repetition.begin(seconds:seconds)
        let refresh=series && action=="/answer"
        if series || finishing {
            // Complete prior analysis on the same thread, but discard unasked prompts.
            block+=1
            prepared=nil
        }
        let id=round, sequence=block
        if series {
            drill?.currentTime=0;drill?.play()
            announcing=introduction != nil
            playCue()
        } else if action=="/answer" && !finishing, let next=prepared {
            prepared=nil
            do {try ask(next)} catch {reset(error.localizedDescription);return}
        }
        worker.serial.async{
            let result=Result{try worker.call(action,data,images,seconds,metrics,refresh:refresh)}
            DispatchQueue.main.async{
                guard id==self.round else{return}
                do {
                    let reply=try result.get()
                    guard self.block==sequence else{return}
                    if action=="/prepare" {
                        self.introduction=reply.intro
                        self.repetition.neutral=reply.clips ?? []
                        self.request("/start",Data(self.topic.utf8))
                    } else if action=="/answer" && !finishing && !refresh {
                        guard let text=reply.text, let audio=reply.audio, reply.step==self.step+1 else{
                            throw Failure("Нарушена очередь вопросов")
                        }
                        if let value=reply.score {withAnimation(.easeInOut(duration:0.65)){self.score=value}}
                        let cue=Cue(text:text,audio:audio)
                        if self.phase == .waiting {try self.ask(cue)}
                        else {self.prepared=cue}
                    } else if self.repetition.active {self.pending=reply}
                    else {try self.present(reply)}
                } catch {self.reset(error.localizedDescription)}
            }
        }
    }
    private func ask(_ cue:Cue) throws {
        step+=1;question=cue.text
        try playQuestion(cue.audio)
    }
    private func playQuestion(_ audio:Data) throws {
        phase = .speaking;message="Руслан говорит…"
        let p=try AVAudioPlayer(data:audio)
        player=p;p.delegate=self;p.isMeteringEnabled=true
        mix()
        lastTick=ProcessInfo.processInfo.systemUptime
        timer=Timer.scheduledTimer(withTimeInterval:0.05,repeats:true){[weak self] _ in
            guard let self,let player=self.player else{return}
            self.tick()
            player.updateMeters()
            self.level=min(1,pow(10,Double(player.averagePower(forChannel:0))/20)*5)
        }
        guard p.play() else{throw Failure("Не удалось воспроизвести вопрос.")}
    }
    func present(_ r:Reply) throws {
        guard let audio=r.audio,let text=r.text,let number=r.step else{throw Failure("Неполный ответ Astra")}
        if let clips=r.clips {repetition.context=clips}
        step=number;question=text
        let done=r.final == true
        if !done {
            prepared=r.spare
            if let value=r.score {withAnimation(.easeInOut(duration:0.65)){score=number==1 ? 50:value}}
            try playQuestion(audio)
            return
        }
        let p=try AVAudioPlayer(data:audio)
        player=p;p.delegate=self
        if done {
            stopCamera();frozen=r
            music?.stop();music=nil;drill?.stop();drill=nil
            guard let certainty=r.confidence,(0...100).contains(certainty) else{throw Failure("Astra не вернула уверенность в выводе.")}
            confidence=certainty
            reviews=r.reviews ?? [];conflicts=r.contradictions ?? []
            if let a=r.missing,let b=r.improve,let c=r.experiment {
                var note=Note(missing:a,improve:b,experiment:c)
                note.prediction=r.verdict;note.confidence=certainty;note.baselinePasses=repetition.pass
                reportID=note.id;archive.add(note)
            }
            verdict=["yes":"СКОРЕЕ ДА","no":"СКОРЕЕ НЕТ","truth":"ПРАВДА","lie":"ЛОЖЬ"][r.verdict ?? ""] ?? "МАЛО ДАННЫХ"
            let id=round
            DispatchQueue.main.asyncAfter(deadline:.now()+1.6){ [weak self] in
                guard let self, self.round==id else{return}
                withAnimation(.easeOut(duration:0.5)){self.revealed=true}
            }
            withAnimation(.easeOut(duration:0.45)){phase = .final}
            message="Игровая догадка. А как было на самом деле?"
        }
        guard p.play(atTime:p.deviceCurrentTime+0.01) else{throw Failure("Не удалось воспроизвести вопрос.")}
    }
    func audioPlayerDidFinishPlaying(_ p:AVAudioPlayer,successfully ok:Bool){
        guard player===p,phase == .speaking else{return}
        timer?.invalidate();tick()
        if remaining==0 {if repetition.active {skipSequence()} else {request("/finish",Data())};return}
        guard ok else{reset("Не удалось озвучить вопрос.");return}
        if announcing {announcing=false;playCue();return}
        record()
    }
    private var cueStart=0.0
    func record(){
        cueStart=ProcessInfo.processInfo.systemUptime
        let r=Recorder();rec=r
        do {try r.start()} catch {reset(error.localizedDescription);return}
        if video {frames.begin()}
        signals=Signals();hz=nil;volume = -90
        lastTick=ProcessInfo.processInfo.systemUptime
        silence=PauseDetector();countdown=nil;phase = .recording;mix();message="Говорите";elapsed=0
        timer=Timer.scheduledTimer(withTimeInterval:0.08,repeats:true){[weak self] _ in
            guard let self,let rec=self.rec else{return}
            let (time,peak,rms)=rec.snapshot()
            let delay=self.silence.update(time:time,rms:rms)
            self.countdown=self.repetition.active ? nil:delay.map{max(0,$0-(3-self.pauseLength))}
            if !self.silence.holding {self.message="Говорите"}
            self.tick()
            self.hz=rms>0.005 ? rec.pitch():nil
            self.volume=20*log10(max(0.000032,rms))
            self.signals.add(time,rms,self.hz)
            self.elapsed=Int(time);self.level=min(1,peak*6)
            if self.repetition.active {
                if delay != nil || time>=3.2 || self.remaining==0 || ProcessInfo.processInfo.systemUptime-self.cueStart>4 {self.completeCue()}
            } else if self.countdown==0 || time>=45 || self.remaining==0 {self.send()}
        }
    }
    func send(){
        guard phase == .recording,!repetition.active else{return}
        timer?.invalidate();countdown=nil
        guard let data=rec?.wav() else{
            _=frames.take()
            if remaining<=5 {rec=nil;request("/finish",Data());return}
            rec=nil;phase = .speaking;message="Не слышно ответа. Повторите запись.";player=nil;return
        }
        rec=nil
        request("/answer",data)
    }
    private func playCue(){
        guard let cue=announcing ? introduction : repetition.queue.first else{return}
        phase = .speaking;level=0;mix();music?.setVolume(0,fadeDuration:0.1)
        do {
            let sound=try AVAudioPlayer(data:cue.audio)
            player=sound;sound.delegate=self;sound.isMeteringEnabled=true
            lastTick=ProcessInfo.processInfo.systemUptime
            timer=Timer.scheduledTimer(withTimeInterval:0.05,repeats:true){[weak self] _ in
                guard let self,let player=self.player else{return}
                self.tick();player.updateMeters()
                self.level=min(1,pow(10,Double(player.averagePower(forChannel:0))/20)*5)
            }
            if !sound.play(){skipSequence()}
        } catch {skipSequence()}
    }
    private func completeCue(){
        guard repetition.active else{return}
        timer?.invalidate();rec?.stop();rec=nil
        let (_,face)=frames.take()
        repetition.log(signals,face:face)
        if repetition.pass==1 && signals.first != nil {
            samples.append(signals.summary.merging(face){a,_ in a})
            baseline=Signals.baseline(samples)
        }
        repetition.queue.removeFirst()
        if repetition.active && remaining>8 {playCue()} else {skipSequence()}
    }
    func skipSequence(){
        timer?.invalidate();player?.stop();player=nil;rec?.stop();rec=nil
        announcing=false;drill?.stop();_=frames.take();repetition.queue=[];phase = .waiting;mix()
        if let next=pending {
            pending=nil
            do{try present(next)}catch{reset(error.localizedDescription)}
        }
    }
    func disclose(_ truth:Disclosure){
        guard let worker,let prediction=frozen?.verdict,!reviewing,analysis==nil else{return}
        let id=round
        reviewing=true;reviewError=""
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Result{try worker.call("/review",JSONEncoder().encode(truth),[],0)}
            DispatchQueue.main.async{
                guard id==self.round else{return}
                self.reviewing=false
                do{
                    let reply=try result.get()
                    guard let why=reply.mistake,let missed=reply.missed,let change=reply.change else{throw Failure("Неполный разбор")}
                    let audit=Assessment(mode:truth.mode,actual:truth.actual,answers:truth.answers,
                        outcome:truth.outcome(prediction),why:why,missed:missed,change:change)
                    self.analysis=audit
                    if let i=self.archive.entries.firstIndex(where:{$0.id==self.reportID}) {
                        self.archive.entries[i].analysis=audit;self.archive.save()
                    }
                    worker.close();self.worker=nil
                }catch{self.reviewError=error.localizedDescription}
            }
        }
    }
    var retry:Bool {phase == .speaking && player==nil}
}
struct Pulse:View {
    var amplitude:Double
    var tint:Color=lime
    var body:some View {
        Canvas { context,size in
            let count=Int(size.width/5)
            for i in 0..<count{
                let x=Double(i)/Double(count)-0.5
                let h=3+amplitude*(size.height-4)*exp(-16*x*x)*(0.18+0.82*abs(sin(Double(i)*0.82)*cos(Double(i)*0.22)))
                context.fill(Path(CGRect(x:Double(i)*5,y:(size.height-h)/2,width:2,height:h)),with:.color(tint))
            }
        }.frame(height:72)
    }
}
struct Gauge:View,Animatable {
    var value:Double
    var final:Bool
    var animatableData:Double {
        get{value}
        set{value=newValue}
    }
    var body:some View {
        let color=Color(hue:(1-value/100)*0.31,saturation:0.73,brightness:1)
        VStack(spacing:12){
            HStack{
                Text("ИНДЕКС ПОДОЗРЕНИЯ").font(.system(.caption,design:.monospaced))
                Spacer()
                Text("\(Int(value.rounded())) / 100").font(.system(size:final ? 44:24,design:.monospaced)).foregroundStyle(color)
            }
            GeometryReader{ rect in
                Capsule().fill(.white.opacity(0.12)).overlay(alignment:.leading){
                    Capsule().fill(color).frame(width:rect.size.width*value/100)
                }
            }.frame(height:5)
        }
    }
}
struct Screen:View {
    @StateObject var game=Game()
    @FocusState private var focused:Bool
    var setup:some View {
        VStack(spacing:18) {
            Optic().frame(height:238)
            Text("ПРОТОКОЛ  06     /     03 МИН").font(.system(size:11,weight:.medium,design:.monospaced)).tracking(3).foregroundStyle(amber)
            Text("Ваше утверждение").font(.system(size:44,weight:.medium)).tracking(-1.3)
            Text("Введите вопрос или утверждение. У Astra три минуты на проверку.").foregroundStyle(.secondary)
            HStack(spacing:16) {
                Text("›").font(.system(size:32,weight:.light)).foregroundStyle(amber)
                TextField("",text:$game.topic,prompt:Text("Я никогда не брал чужие деньги").foregroundColor(.white.opacity(0.42)))
                    .focused($focused).textFieldStyle(.plain).font(.system(size:20))
                    .onSubmit {game.permissions()}
                Button(action:game.permissions){
                    Image(systemName:"arrow.right").font(.system(size:21,weight:.medium)).foregroundStyle(ink)
                        .frame(width:54,height:40).background(amber)
                }.buttonStyle(.plain).accessibilityLabel("Начать проверку").help("Продолжить · Enter")
            }.padding(.top,16).padding(.bottom,12)
                .overlay(alignment:.bottom){Rectangle().fill(amber.opacity(focused ? 1:0.45)).frame(height:1)}
            if !game.message.isEmpty {Text(game.message).foregroundStyle(amber).lineLimit(3)}
        }.frame(maxWidth:620).frame(maxWidth:.infinity).onAppear {focused=true}
    }
    var ending:some View {
        VStack(spacing:15) {
            Text(game.topic).font(.system(size:23,weight:.medium)).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.65).frame(maxWidth:700).textSelection(.enabled)
            Optic(tint:game.revealed ? game.verdictColor:amber).frame(height:112)
            Text("ДОПРОС ОКОНЧЕН").tracking(5).font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
            Text(game.verdict).font(.system(size:62,weight:.bold)).tracking(5).foregroundStyle(game.verdictColor)
                .opacity(game.revealed ? 1:0).scaleEffect(game.revealed ? 1:1.12)
            Text(game.question).font(.system(size:20)).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7).frame(maxWidth:650).opacity(game.revealed ? 1:0)
            HStack(spacing:14){
                Text("УВЕРЕННОСТЬ ASTRA В ВЫВОДЕ").font(.system(.caption,design:.monospaced)).tracking(1)
                Text("\(game.confidence)%").font(.system(size:27,weight:.medium,design:.monospaced)).foregroundStyle(amber)
            }.opacity(game.revealed ? 1:0)
            HStack(spacing:24){
                action(game.analysis==nil ? "Раскрыть правду":"Разбор раунда"){game.showingReport=true}
                Button("Карта фактов"){game.mapFirst=true;game.showingReport=true}.buttonStyle(.plain)
                Button("Новый раунд"){game.reset()}.buttonStyle(.plain)
                Button("Подробнее"){game.details=true}.buttonStyle(.plain).foregroundStyle(amber)
            }.opacity(game.revealed ? 1:0).disabled(!game.revealed)
        }.frame(maxWidth:.infinity)
    }
    var permissions:some View {
        Group {
            Text("Камера и звук").font(.system(size:40,weight:.medium))
            HStack(spacing:14){
                permission(game.video ? "Камера включена" : "Разрешить камеру","video",game.video){game.allow(.video)}
                permission(game.mic ? "Микрофон включён" : "Разрешить микрофон","mic",game.mic){game.allow(.audio)}
            }.disabled(game.asking)
            if !game.message.isEmpty {Text(game.message).foregroundStyle(.orange)}
            Toggle("Быстрый темп · автоотправка через 2,1 с тишины",isOn:$game.rapid).tint(amber)
            Toggle("Baseline · быстрые серии повторений с красным экраном",isOn:$game.useBaseline).tint(amber)
            Text("В OpenAI отправляются голос и, если камера включена, до двух кадров ответа. Для повторов передаются только измерения.").font(.caption).foregroundStyle(.secondary)
            action("Начать раунд  →"){game.start()}.disabled(!game.mic || game.asking).opacity(game.mic ? 1:0.35)
        }
    }
    func permission(_ title:String,_ symbol:String,_ enabled:Bool,_ tap:@escaping ()->Void)->some View {
        Button(action:tap){
            Label(title,systemImage:enabled ? "checkmark.circle.fill":symbol).font(.headline)
                .padding(18).frame(maxWidth:.infinity).foregroundStyle(enabled ? lime:.white)
                .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
        }.buttonStyle(.plain)
    }
    var round:some View {
        Group{
            HStack(spacing:26){
                VStack(alignment:.leading,spacing:18){
                    Text(game.step==0 ? "ПОДКЛЮЧЕНИЕ":"ВОПРОС  \(game.step)")
                        .font(.system(.body,design:.monospaced)).foregroundStyle(lime)
                    Text(game.question.isEmpty ? "Готовлю вопросы…":game.question)
                        .font(.system(size:game.camera==nil ? 35:28,weight:.medium))
                        .minimumScaleFactor(0.55).lineLimit(8).frame(maxWidth:.infinity,alignment:.leading)
                }
                if let camera=game.camera {
                    Mirror(session:camera).frame(width:290,height:245).overlay{FaceOverlay(trace:game.trace)}.overlay(alignment:.bottom){ExpressionBars(trace:game.trace)}.clipShape(RoundedRectangle(cornerRadius:14))
                }
            }.frame(minHeight:245)
            if game.phase != .final {
                Pulse(amplitude:game.phase == .waiting ? 0:0.06+0.94*game.level,tint:game.phase == .recording ? .red:game.phase == .waiting ? .gray:lime)
            }
            Text(game.phase == .recording ? game.reading : " ")
                .font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Gauge(value:Double(game.score),final:false)
            HStack{
                if game.phase == .recording {
                    Circle().fill(.red).frame(width:9,height:9)
                    if let delay=game.countdown {
                        Button(action:game.hold){
                            HStack{
                                ZStack{
                                    Circle().stroke(amber.opacity(0.24),lineWidth:2)
                                    Circle().trim(from:0,to:delay/game.pauseLength).stroke(amber,lineWidth:2).rotationEffect(.degrees(-90))
                                    Text(String(max(1,Int(ceil(delay))))).monospacedDigit()
                                }.frame(width:30,height:30)
                                Text("До отправки").foregroundStyle(.secondary)
                                Text("Я ещё думаю  ×").foregroundStyle(amber).padding(10).background(amber.opacity(0.12))
                            }
                        }.buttonStyle(.plain)
                    } else {Text("\(game.message)   \(game.elapsed) / 45 с").monospacedDigit()}
                } else {Text(game.message).foregroundStyle(.secondary)}
                Spacer()
                if game.phase == .recording {SendArrow(send:game.send)}
                else if game.phase == .final {action("Новый раунд"){game.reset()}}
                else if game.retry {action("Повторить"){game.record()}}
            }.frame(height:48)
        }
    }
    var body:some View{
        VStack(alignment:.leading,spacing:22){
            HStack{
                Image(systemName:"waveform.path.ecg").foregroundStyle(amber)
                Text("LIE DETECTOR").font(.system(size:14,weight:.semibold,design:.monospaced)).tracking(3)
                Spacer()
                if game.phase == .setup {
                    Button("Подробнее"){game.details=true}.buttonStyle(.plain).foregroundStyle(amber)
                }
                if game.phase != .permissions && game.phase != .setup {
                    if game.phase != .final {
                        Button(action:game.toggleMusic){
                            Image(systemName:game.muted ? "speaker.slash":"speaker.wave.2")
                        }.buttonStyle(.plain).help(game.muted ? "Включить музыку":"Выключить музыку")
                    }
                    if game.phase != .final && game.phase != .deciding {
                        Text(game.clock).font(.system(.title2,design:.monospaced)).foregroundStyle(game.remaining<=15 ? .orange:lime).padding(.trailing,24)
                    }
                    Button("Завершить"){game.reset()}.buttonStyle(.plain)
                }
            }.font(.system(size:16))
            Divider()
            Spacer(minLength:0)
            if game.phase == .setup {setup}
            else if game.phase == .permissions {permissions}
            else if game.repetition.active {BaselinePanel(game:game)}
            else if game.phase == .final {ending}
            else if game.phase == .deciding {Intermission(final:true)}
            else {round}
            Spacer(minLength:0)
            Divider()
            HStack{Text("GPT-6.3 ASTRA    /    0.6.1");Spacer()}
                .foregroundStyle(.secondary).font(.system(.caption,design:.monospaced))
        }.padding(.horizontal,44).padding(.vertical,24)
        .frame(minWidth:820,idealWidth:940,minHeight:720,idealHeight:760)
        .background(RadialGradient(colors:[Color(red:0.145,green:0.096,blue:0.067),Color(red:0.041,green:0.045,blue:0.047)],center:.init(x:0.5,y:0.31),startRadius:0,endRadius:470)).preferredColorScheme(.dark)
        .sheet(isPresented:$game.showingReport,onDismiss:{game.mapFirst=false}){
            RoundReport(game:game,mapFirst:game.mapFirst)
        }
        .sheet(isPresented:$game.details){
            Details(archive:game.archive,reviews:game.reviews,conflicts:game.conflicts,reportID:game.reportID)
        }
        .overlay{if game.repetition.active {Rectangle().stroke(.red.opacity(0.65),lineWidth:3).allowsHitTesting(false)}}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in game.reset()}
        .onDisappear{game.reset()}
    }
    func action(_ text:String,_ run:@escaping ()->Void)->some View {
        Button(action:run){Text(text).font(.headline).foregroundStyle(ink).padding(.horizontal,26).frame(height:46).background(amber,in:RoundedRectangle(cornerRadius:3))}.buttonStyle(.plain)
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationDidFinishLaunching(_ notification:Notification){if let url=Bundle.main.url(forResource:"Pulse",withExtension:"icns"){NSApp.applicationIconImage=NSImage(contentsOf:url)};NSApp.activate(ignoringOtherApps:true)}
}
@main struct LieDetector:App{
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body:some Scene{
        Window("Lie detector",id:"main"){Screen()}.windowStyle(.hiddenTitleBar).windowResizability(.contentMinSize)
    }
}
