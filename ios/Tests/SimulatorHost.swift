// Combined with Keyboard.swift only in isolated simulator hosts by simulator-test.sh.
#if targetEnvironment(simulator)
@MainActor final class Field:NSObject,UITextDocumentProxy {
    let input:UITextView
    let documentIdentifier=UUID()
    init(_ input:UITextView){self.input=input}
    var returnKeyType:UIReturnKeyType { get {input.returnKeyType} set {input.returnKeyType=newValue} }
    var documentInputMode:UITextInputMode? {nil}
    var documentContextBeforeInput:String? {(input.text as NSString).substring(to:input.selectedRange.location)}
    var documentContextAfterInput:String? {(input.text as NSString).substring(from:NSMaxRange(input.selectedRange))}
    var selectedText:String? {(input.text as NSString).substring(with:input.selectedRange)}
    func adjustTextPosition(byCharacterOffset offset:Int){
        let p=max(0,min((input.text as NSString).length,input.selectedRange.location+offset))
        input.selectedRange=NSRange(location:p,length:0)
    }
    var hasText:Bool {input.hasText}
    func insertText(_ t:String){input.insertText(t)}
    func deleteBackward(){input.deleteBackward()}
    func setMarkedText(_ t:String,selectedRange:NSRange){input.setMarkedText(t,selectedRange:selectedRange)}
    func unmarkText(){input.unmarkText()}
}
@main final class App:UIResponder,UIApplicationDelegate {
    var window:UIWindow?
    let controller=Keyboard()
    let editor=UITextView()
    let system=UITextField()
    func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool {
        let w=UIWindow(frame:UIScreen.main.bounds);window=w
        let root=UIViewController();w.rootViewController=root;root.view.backgroundColor = .systemGroupedBackground
        let title=UILabel(frame:CGRect(x:18,y:88,width:330,height:46))
        title.font = .boldSystemFont(ofSize:30)
        title.text=Bundle.main.bundleIdentifier?.hasSuffix("chat")==true ? "聊天":"笔记"
        root.view.addSubview(title)
        system.frame=CGRect(x:16,y:152,width:350,height:46)
        system.placeholder="系统键盘";system.borderStyle = .roundedRect
        root.view.addSubview(system)
        editor.backgroundColor = .secondarySystemGroupedBackground
        editor.font = .systemFont(ofSize:20)
        editor.layer.cornerRadius=12;editor.frame=CGRect(x:16,y:216,width:356,height:136)
        root.view.addSubview(editor)
        controller.fixture=Field(editor)
        controller.loadViewIfNeeded()
        // UITextView.inputView lacks the system extension's sizing host.
        guard let pane=controller.view else { report("FAIL pane"); return true }
        // Exercise both the original preview and the smaller extension area seen on device.
        let compressed = Bundle.main.bundleIdentifier?.hasSuffix("note")==true
        let top:CGFloat = compressed ? 17 : 0
        let height:CGFloat = compressed ? 226 : 263+2.0/3
        let container=UIInputView(frame:CGRect(x:0,y:0,width:w.bounds.width,height:height+top),inputViewStyle:.keyboard)
        container.backgroundColor = .clear
        container.isOpaque = false
        container.allowsSelfSizing=true
        container.heightAnchor.constraint(equalToConstant:height+top).isActive=true
        pane.autoresizingMask=[]
        pane.translatesAutoresizingMaskIntoConstraints=false
        container.addSubview(pane)
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo:container.topAnchor,constant:top),
            pane.leadingAnchor.constraint(equalTo:container.leadingAnchor),
            pane.widthAnchor.constraint(equalTo:container.widthAnchor),
            pane.heightAnchor.constraint(equalToConstant:height)
        ])
        editor.inputView=container
        w.makeKeyAndVisible()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds:400000000)
            self.report("boot")
            self.editor.becomeFirstResponder()
            self.controller.viewWillAppear(false)
            try? await Task.sleep(nanoseconds:600000000)
            do { try await self.controller.stress(self) }
            catch {self.report("FAIL "+String(describing:error))}
        }
        return true
    }
    func report(_ s:String){
        let file=URL.documentsDirectory.appendingPathComponent("result.txt")
        try? (s+"\n").write(to:file,atomically:true,encoding:.utf8)
    }
}
private struct CheckFailure:Error,CustomStringConvertible {
    let description:String
    init(_ reason:String) {description=reason}
}
extension Keyboard {
    func stress(_ app:App) async throws {
        let editor=app.editor
        func pause(_ ms:UInt64) async {try? await Task.sleep(nanoseconds:ms*1000000)}
        func press(_ t:String) throws {
            guard let key=keys.first(where:{!$0.isHidden && $0.token==t}) else{throw CheckFailure("Missing key "+t)}
            key.sendActions(for:.touchDown);key.sendActions(for:.touchUpInside)
        }
        func expect(_ value:Bool,_ message:String) throws {if !value{throw CheckFailure(message)}}
        let n=Bundle.main.bundleIdentifier?.hasSuffix("chat")==true ? 0:1
        app.report("switching")
        for run in 0..<12 {
            viewWillDisappear(false)
            let hiddenCount=layoutExecutions
            layoutKeys()
            try expect(layoutExecutions==hiddenCount && timer==nil,"hidden keyboard work")
            try expect(app.system.becomeFirstResponder(),"system focus")
            await pause(240)
            if run==0 {
                app.report("system")
                await pause(900)
            }
            try expect(editor.becomeFirstResponder(),"custom focus")
            viewWillAppear(false)
            await pause(240)
        }
        await pause(600)
        guard view.window != nil && keys.count>25 else {app.report("FAIL view "+String(describing:view.bounds)+" count "+String(keys.count)+" window "+String(view.window != nil));return}
        print("content-height",view.bounds.height,"bar",bar,"mic",keys.last?.frame.width ?? 0)
        fflush(stdout)
        try expect(status.isHidden && status.text==nil && restore.isHidden && expand.isHidden,"idle strip")
        guard let q=keys.first(where:{$0.token=="q"}) else {throw CheckFailure("q")}
        q.layoutIfNeeded()
        try expect(abs(q.cap.frame.height-43)<0.4 && abs(view.bounds.height-(n==0 ? 263+2.0/3 : 226))<0.5,"compressed key geometry")
        let startLayoutCount=layoutExecutions
        let staticStart=CACurrentMediaTime()
        for _ in 0..<1000 {layoutKeys()}
        try expect(layoutExecutions==startLayoutCount,"static keys relaid out")
        print("static 1000 layout checks ms",(CACurrentMediaTime()-staticStart)*1000,"rebuilds",layoutExecutions-startLayoutCount)
        print("theme",view.traitCollection.userInterfaceStyle.rawValue)
        fflush(stdout)
        app.report("typing")
        chinese=true;plane = .letters;layoutKeys()
        editor.text="前后"
        editor.selectedRange=NSRange(location:1,length:0)
        for c in "nihao" {try press(String(c))}
        await pause(200)
        try expect(editor.text=="前nihao后" && editor.markedTextRange != nil,"marked text in field "+editor.text)
        try expect(status.isHidden && status.text==nil && candidates.first?.0=="你好" && candidates.allSatisfy{Pinyin.chineseOnly($0.0)},"Chinese strip")
        try expect(!expand.isHidden && !candidateFrames.isEmpty && candidateFrames[0].minX==7,"first column")
        expand.sendActions(for:.touchUpInside)
        try expect(expanded && keys.allSatisfy{$0.isHidden},"expanded grid")
        expand.sendActions(for:.touchUpInside)
        try press("delete")
        try expect(editor.text=="前niha后","marked delete")
        try press("o");try press("space");await pause(200)
        try expect(editor.text=="前你好后" && editor.markedTextRange==nil,"commit "+editor.text)
        try press("n");try press("delete")
        try expect(editor.text=="前你好后" && editor.markedTextRange==nil,"empty delete "+editor.text)
        await pause(60)
        editor.selectedRange=NSRange(location:1,length:2)
        for c in "zhongguo" {
          try press(String(c))
          try expect(fixture.selectedText=="你好","native selection should remain until commit")
        }
        try press("space");await pause(150)
        try expect(editor.text=="前中国后","system selection "+editor.text)
        try press("a");try press("b");try press("return")
        try expect(editor.text=="前中国ab后","raw commit "+editor.text)
        try press("n");try press("i")
        editor.unmarkText();editor.selectedRange=NSRange(location:0,length:0)
        selectionDidChange(nil)
        try expect(input.isEmpty,"cursor moved")
        editor.text=""
        for _ in 0..<12 {
            for c in "nihao" {try press(String(c))}
            try press("space")
        }
        for _ in 0..<150 {if !choosing && input.isEmpty {break};await pause(20)}
        try expect(editor.text==String(repeating:"你好",count:12),"fast pinyin "+editor.text)
        for c in "yuyinshuru" {try press(String(c))}
        await pause(120)
        try expect(buttons.count>0 && buttons.count<20,"lazy candidates")
        buttons.first?.sendActions(for:.touchUpInside)
        await pause(150)
        try expect(editor.text.hasSuffix("语音输入"),"candidate")
        tool("cC")
        try press("1");try press("symbols");try press("+");try press("123");try press("2")
        await pause(160)
        try expect(candidates.first?.0=="3","calculator")
        try press("space");await pause(160)
        try expect(editor.text.hasSuffix("3") && plane == .letters,"tool commit")
        app.report("buttons")
        try expect(grids.keys.contains(where:{$0.plane == .emoji}) && !keys.contains(where:{$0.token == "😀"}),"prewarm without emoji views")
        let firstPage=CACurrentMediaTime()
        try press("emoji")
        let firstCost=(CACurrentMediaTime()-firstPage)*1000
        try press("😀")
        try expect(editor.text.hasSuffix("😀"),"emoji input")
        try press("lang")
        var costs=[Double]()
        for _ in 0..<24 {
            let start=CACurrentMediaTime()
            try press("emoji")
            try press("ABC")
            costs.append((CACurrentMediaTime()-start)*500)
        }
        print("first emoji ms",firstCost,"median subsequent page ms",costs.sorted()[12],"visible keys",keys.filter{!$0.isHidden}.count)
        fflush(stdout)
        for _ in 0..<6 {
            for c in "qwertyuiopasdfghjklzxcvbnm"{try press(String(c))}
            try press("shift");try press("a");try press("return");try press("delete")
            try press("123")
            for c in "1234567890-/:;()$&@\".,?!'" {try press(String(c))}
            try press("symbols")
            for c in "[]{}#%^*+=_\\|~<>€£¥•.,?!'" {try press(String(c))}
            try press("123");try press("ABC")
        }
        try press("emoji");try press("lang");try press("123")
        for c in "-/:;()¥&@“。，？！、"{try press(String(c))}
        try press("symbols")
        for c in "_\\|～《》$€…·…—「」”"{try press(String(c))}
        try press("ABC")
        try press("shift");try press("shift");try expect(caps,"lock");try press("shift")
        for mode:Plane in [.digits,.decimal] {
            plane=mode;layoutKeys()
            for c in "1234567890"{try press(String(c))};try press("delete");if mode == .decimal{try press(".")}
        }
        plane = .letters;layoutKeys()
        guard let back=keys.first(where:{$0.token=="delete"}) else {throw CheckFailure("delete")}
        back.sendActions(for:.touchDown);await pause(750);back.sendActions(for:.touchCancel)
        let settled=editor.text;await pause(170);try expect(editor.text==settled,"delete repeat stops")
        app.report("trackpad")
        editor.text="左右一二三四五六"
        editor.selectedRange=NSRange(location:1,length:0)
        guard let space=keys.first(where:{$0.token=="space"}) else {throw CheckFailure("space")}
        space.sendActions(for:.touchDown);await pause(420)
        try expect(trackingPad,"hold")
        movePad(CGPoint(x:lastPoint.x+8,y:lastPoint.y))
        try expect(editor.selectedRange.location==2,"actual cursor")
        overlay.anchor?()
        movePad(CGPoint(x:lastPoint.x+40,y:lastPoint.y))
        movePad(CGPoint(x:lastPoint.x-16,y:lastPoint.y))
        try expect(span?.text=="一二三","reversal")
        space.sendActions(for:.touchUpInside)
        try expect(editor.text=="左右一二三四五六","drag changed text")
        try expect(insert("新") && editor.text=="左右新四五六","replace "+editor.text)
        span=Span(doc)
        let shift=span?.move(-2) ?? 0
        fixture.adjustTextPosition(byCharacterOffset:shift)
        try expect(insert("两") && editor.text=="左两四五六","negative replace")
        span=Span(doc);_=span?.move(1)
        let unchanged=editor.text
        try expect(!insert("改") && editor.text==unchanged,"stale location")
        editor.text="前你好后"
        editor.selectedRange=NSRange(location:1,length:0)
        space.sendActions(for:.touchDown);await pause(420)
        overlay.anchor?()
        movePad(CGPoint(x:lastPoint.x+16,y:lastPoint.y))
        try expect(span?.text=="你好" && editor.selectedRange.length==0,"virtual range and host selection must be distinguished")
        print("virtual span length 2, host selected length", editor.selectedRange.length);fflush(stdout)
        endPad(cancel:true)
        editor.text=""
        app.report("web bridge")
        let bridge=KeyAudio()
        var began=false,ended=false,bytes=0
        bridge.onStart={began=true}
        bridge.onEnd={ended=true;bytes=$0?.count ?? 0}
        bridge.begin(in:view)
        for _ in 0..<160 {if began || ended {break};await pause(50)}
        try expect(began && !ended,"WebKit startup "+bridge.failure)
        await pause(200)
        bridge.stop()
        for _ in 0..<60 {if ended {break};await pause(50)}
        try expect(ended && bytes>=1600,"WebKit shutdown")
        print("PASS WKWebView synthetic PCM",bytes);fflush(stdout)
        app.report("microphone")
        timer?.invalidate();timer=nil;signal=nil;epoch+=1
        access=true
        let idle=Pulse(session:"",phase:"idle",hint:"")
        Group.write(idle,"pulse")
        receive(idle,nil)
        for cycle in 0..<25 {
            issued = .distantPast
            for _ in 0..<20 {try press("mic")}
            guard let start=Group.read("command",as:Command.self) else {app.report("FAIL missing start");return}
            try expect(start.action=="start" && outstanding==start.id,"start")
            let active=Pulse(session:start.id,phase:"recording",hint:"正在听")
            receive(active,nil);issued = .distantPast
            for _ in 0..<20{try press("mic")}
            guard let stop=Group.read("command",as:Command.self) else {throw CheckFailure("stop")}
            try expect(stop.action=="stop" && stop.id==start.id && pending==start.id,"stop")
            receive(Pulse(session:stop.id,phase:"working",hint:"正在转写"),nil)
            for _ in 0..<10{try press("mic")}
            let output=Output(id:start.id,text:"语音")
            if cycle==1 {editor.insertText("变动")}
            let before=editor.text ?? ""
            let expected=cycle==1 ? before:(before as NSString).replacingCharacters(in:editor.selectedRange,with:"语音")
            receive(idle,output);receive(idle,output)
            if editor.text != expected {app.report("FAIL cycle=\(cycle) actual=\(editor.text ?? "") expected=\(expected)");return}
            if cycle%5==0 {await pause(20)}
        }
        app.report("real model")
        try FileManager.default.createDirectory(at:URL.cachesDirectory.appendingPathComponent("Library"),withIntermediateDirectories:true)
        let phone=Phone()
        await phone.enable()
        try expect(phone.ready,"engine")
        let rows=phone.recent.count
        for i in 0..<6 {
            phone.localNano=(i==1)
            Capture.silent = i==0
            issued = .distantPast
            receive(Group.read("pulse",as:Pulse.self),nil)
            try press("mic")
            for _ in 0..<40 {await pause(25); if phone.phase=="recording"{break}}
            try expect(phone.phase=="recording","real start")
            receive(Group.read("pulse",as:Pulse.self),nil)
            await pause(330)
            for _ in 0..<10{try press("mic")}
            for _ in 0..<600 {await pause(25);if phone.phase=="idle"{break}}
            if phone.phase != "idle" || phone.retryAvailable {app.report("FAIL waiting "+phone.hint);return}
            let result:Output?=Group.read("last",as:Output.self)
            if i==0 {
                try expect(phone.recent.count==rows,"silent")
                issued = .distantPast
            } else {
                guard result?.text.contains("语音输入法测试成功")==true else {app.report("FAIL ASR "+phone.hint);return}
                print("model",phone.hint);fflush(stdout)
                try expect(phone.recent.count==min(50,rows+i),"history")
            }
            receive(Group.read("pulse",as:Pulse.self),result)
            if i>0 {try expect(editor.text.contains("语音输入法测试成功"),"actual result")}
            if i==1 {restore.sendActions(for:.touchUpInside)}
        }
        phone.close()
        receive(Group.read("pulse",as:Pulse.self),nil)
        try expect(!ready,"session closed")
        receive(idle,nil)
        issued = .distantPast
        for _ in 0..<20{try press("mic")}
        try expect(outstanding==nil && !ready,"cached idle cannot start a dead phone session")
        try expect(!phone.ready && fallback != nil && notice != nil,"inactive mic did not show standby link")
        let route=Group.read("standby-link",as:StandbyRoute.self)
        guard let route,let url=route.link else {throw CheckFailure("standby route")}
        try expect(route.accepts(url),"standby validation")
        phone.standby(url)
        await pause(200)
        try expect(phone.ready,"standby link did not enable")
        try expect(Group.read("standby-link",as:StandbyRoute.self)==nil,"standby link was reusable")
        phone.close()
        removeFallback()
        app.report("recovery")
        let sample=Capture()
        sample.record()
        let pcm=try SampleBuffer.convert(sample.finish(),rate:sample.rate)
        let rescue=LocalRescue(pcm:pcm)
        guard let recoveryURL=rescue.link else {throw CheckFailure("recover URL")}
        try expect(rescue.stage(),"rescue write")
        let previous=phone.recent.first?.id
        phone.standby(recoveryURL)
        for _ in 0..<600 {await pause(25);if phone.phase=="idle"{break}}
        try expect(!phone.retryAvailable && phone.recent.first?.id != previous && phone.recent.first?.text.contains("语音输入法测试成功")==true,"rescue ASR")
        try expect(LocalRescue.pending()==nil,"rescue not removed")
        phone.standby(recoveryURL)
        try expect(phone.phase=="idle","rescue replay")
        if n==1,let nano=Offline.nanoPath {
            app.report("nano")
            let decoded=try await Offline.shared.decode(pcm,path:nano,words:["语音"])
            try expect(decoded.contains("语音输入法测试成功"),"Nano sample")
            await Offline.shared.unload()
            print("PASS explicit Nano sample");fflush(stdout)
        }
        notice=nil
        editor.returnKeyType = .search
        refreshTraits(reset:true)
        editor.text=""
        for allowed in [true,false] {
            access=allowed
            updateStrip()
            try expect(status.isHidden && restore.isHidden && expand.isHidden && fallback==nil,"idle UI after speech")
        }
        access=true
        app.report("empty")
        await pause(1400)
        let sampleCode = n == 0 ? "hjjh" : "d"
        for c in sampleCode {try press(String(c))}
        await pause(300)
        try expect(search && !candidates.isEmpty && input==sampleCode,"search composition")
        try expect(keys.contains{!$0.isHidden && $0.token=="shift"} && !keys.contains{!$0.isHidden && $0.token=="split"},"shift instead of split")
        let color=view.traitCollection.userInterfaceStyle
        try expect(color == (n==0 ? .light : .dark),"unexpected color scheme")
        try expect(keys.first(where:{$0.token=="space"})?.marker?.text=="拼","space marker")
        func lightSmileInk() -> Bool {
            guard let smile=keys.first(where:{!$0.isHidden && $0.token=="emoji"}), smile.currentImage != nil else { return false }
            var value:CGFloat = 0
            smile.tintColor.resolvedColor(with:view.traitCollection).getWhite(&value,alpha:nil)
            return value>0.5
        }
        try expect(lightSmileInk() == (color == .dark),"initial emoji appearance")
        let glyph=keys.first(where: { !$0.isHidden && $0.token=="emoji" })?.currentImage
        try expect(glyph?.size.width==19 && !view.isOpaque && view.layer.cornerRadius==0 && view.backgroundColor == .clear, "native corner and smile")
        let startAppearanceCount=layoutExecutions
        app.report("appearance")
        for _ in 0..<100 {await pause(100);if view.traitCollection.userInterfaceStyle != color {break}}
        try expect(view.traitCollection.userInterfaceStyle != color && input==sampleCode && editor.markedTextRange != nil,"live appearance")
        try expect(lightSmileInk() == (color != .dark),"live emoji appearance")
        try expect(glyph !== keys.first(where: { !$0.isHidden && $0.token=="emoji" })?.currentImage, "smile template changed")
        try expect(layoutExecutions==startAppearanceCount,"appearance relaid out keys")
        await pause(800)
        app.report("PASS native/custom focus cycles=12, pinyin, symbols, virtual span (no host selection), stale target, 1250 mic taps, 25 synthetic handoffs, 5 real ASR WAV, silence, standby link, offline rescue, theme live")
    }
}
#endif
