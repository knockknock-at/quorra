import Cocoa
import Speech
import AVFoundation
import ApplicationServices

final class App: NSObject, NSApplicationDelegate {
    let engine = AVAudioEngine()
    var recognizer: SFSpeechRecognizer?
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var status: NSStatusItem!
    var state = "停止中"
    var enabled = false
    var recording = false
    var tap = false
    var generation = 0
    var text = ""
    var timer: Timer?
    var limitTimer: Timer?
    var finalizing = false
    let prefs = UserDefaults.standard
    let limits = 10...600
    let pauses = [0, 2, 3, 5, 10]
    let icons = ["quorra", "mic", "wave"]
    var limit: Int { limits.contains(prefs.integer(forKey:"limit")) ? prefs.integer(forKey:"limit") : 30 }
    var pause: Int { let v = prefs.integer(forKey:"pause"); return pauses.contains(v) ? v : 0 }
    var paste: Bool { prefs.object(forKey:"autoPaste") as? Bool ?? false }
    var icon: String { prefs.string(forKey:"icon") ?? "quorra" }
    var target: NSRunningApplication?
    let speaker = AVSpeechSynthesizer()
    var wake: String { UserDefaults.standard.string(forKey: "wake") ?? "クオラ" }
    var holdMode: Bool { prefs.bool(forKey:"holdToTalk") }
    let hotNames = ["⌃⌥F8", "⌥⌘J", "⌃⌥F9"]
    var registration = [String]()
    var downKeys = Set<UInt32>()
    var activeKey: UInt32?
    var lastKey = "未受信"
    var lastStart = "未開始"
    var holdWatch: Timer?
    func installKeys() {
        let err = QInstall { key, pressed in
            (NSApp.delegate as? App)?.keyEvent(key, pressed != 0)
        }
        var available = false
        for i in hotNames.indices {
            let result = err == 0 ? QRegister(UInt32(i)) : err
            registration.append(hotNames[i] + (result == 0 ? " 登録済" : " 登録失敗 (\(result))"))
            if i < 2 && result == 0 { available = true }
        }
        if !available { setState("キー登録失敗・診断を確認") }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(willSleep(_:)),name:NSWorkspace.willSleepNotification,object:nil)
    }
    @objc func willSleep(_ notification: Notification) {
        downKeys.removeAll()
        if holdWatch != nil { enabled = false; cancel() }
    }
    func keyEvent(_ key:UInt32,_ pressed:Bool) {
        guard Int(key) < hotNames.count else { return }
        let name = hotNames[Int(key)]
        if !pressed {
            downKeys.remove(key)
            lastKey = name + " を離しました"
            if activeKey == key { releaseChord() }
            return
        }
        guard downKeys.insert(key).inserted else { return }
        lastKey = name + " 押下"
        if key == 2 {
            if pendingPaste { pasteID += 1; pasteStatus("貼付取消") }
            else if recording || panel != nil || holdWatch != nil { cancel() }
            return
        }
        guard !inSetup, holdWatch == nil, NSApp.modalWindow == nil, !measurement else { return }
        guard holdMode, panel == nil, !recording else { manual(); return }
        let app = NSWorkspace.shared.frontmostApplication
        lastStart = "許可確認中"
        authorize {
            guard self.activeKey == key, self.downKeys.contains(key) else { return }
            self.target = app
            self.start(true,holding:true)
        }
        activeKey = key
        // Key release comes from the registered hot key. Also detect a modifier
        // being released first, only after both modifiers have been observed.
        var seen = false
        let watch = Timer(timeInterval:0.025,repeats:true) { [weak self] t in
            guard let owner = self, owner.activeKey == key else { t.invalidate(); return }
            let flags = NSEvent.modifierFlags
            let chord:NSEvent.ModifierFlags = key == 1 ? [.command,.option] : [.control,.option]
            if flags.contains(chord) { seen = true }
            else if seen { owner.releaseChord() }
        }
        holdWatch = watch
        RunLoop.main.add(watch,forMode:.common)
    }
    func clearWatch() {
        activeKey = nil
        holdWatch?.invalidate()
        holdWatch = nil
    }
    func releaseChord() {
        guard holdWatch != nil else { return }
        if recording { finish() }
        else { lastStart = "録音準備中にキーを離しました"; cancel() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs.register(defaults: ["holdToTalk":true, "review":false, "autoPaste":true, "punctuate":true, "spokenMarks":true, "endPeriod":false])
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.target = self
        status.button?.action = #selector(statusClick(_:))
        _ = status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        refresh()
        installKeys()
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(frontChanged(_:)),
            name:NSWorkspace.didActivateApplicationNotification,object:nil)
        prepareFrontBrowser()
        if !prefs.bool(forKey:"guided07") || AVCaptureDevice.authorizationStatus(for:.audio) != .authorized || SFSpeechRecognizer.authorizationStatus() != .authorized || (paste && !AXIsProcessTrusted()) {
            DispatchQueue.main.async { self.setupGuide() }
        }
    }
    var inSetup = false
    func openPrivacy(_ key:String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + key), NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/System Settings.app"))
    }
    @objc func setupGuide() {
        guard !inSetup, !recording, panel == nil, !measurement else { return }
        inSetup = true
        let mic = AVCaptureDevice.authorizationStatus(for:.audio)
        let speech = SFSpeechRecognizer.authorizationStatus()
        let ax = AXIsProcessTrusted()
        let done = mic == .authorized && speech == .authorized && (ax || !paste)
        let alert = NSAlert()
        alert.messageText = done ? "Quorra の準備ができました" : "Quorra の初期設定"
        let checklist = [(mic == .authorized ? "✓" : "○") + "  マイク　声を録音",
                         (speech == .authorized ? "✓" : "○") + "  音声認識　日本語に変換",
                         (ax ? "✓" : "○") + "  アクセシビリティ　自動貼り付け"]
        var title = "完了"
        var note = "入力欄にカーソルを置いて、" + (holdMode ? "⌥⌘J を押しながら話し、離します。" : "⌥⌘J で録音を開始・停止します。")
        if mic != .authorized {
            title = mic == .notDetermined ? "マイクの許可へ" : "マイク設定を開く"
            note = "マイクと音声認識を順に許可します。確認画面では「許可」を選んでください。"
        } else if speech != .authorized {
            title = speech == .notDetermined ? "音声認識の許可へ" : "音声認識設定を開く"
            note = "「音声認識」で Quorra を許可してください。"
        } else if !ax && paste {
            title = "アクセシビリティを開く"
            note = "Quorra をオンにしてください。表示されない場合は ＋ から ~/Applications/Quorra.app を追加します。更新後は再起動が必要な場合があります。"
        }
        alert.informativeText = checklist.joined(separator:"\n") + "\n\n" + note
        alert.addButton(withTitle:title)
        if !done {
            alert.addButton(withTitle:"あとで")
            if mic == .authorized && speech == .authorized {
                alert.addButton(withTitle:"コピーのみで使う")
            }
        }
        NSApp.activate(ignoringOtherApps:true)
        let result = alert.runModal()
        inSetup = false
        if result == .alertThirdButtonReturn {
            prefs.set(false,forKey:"autoPaste")
            prefs.set(true,forKey:"guided07")
            setState("コピーのみ")
            return
        }
        guard result == .alertFirstButtonReturn else { return }
        if done {
            prefs.set(true,forKey:"guided07")
            NSApp.hide(nil)
            return
        }
        if mic == .notDetermined {
            inSetup = true
            AVCaptureDevice.requestAccess(for:.audio) { _ in DispatchQueue.main.async {
                self.inSetup = false
                self.setupGuide()
            }}
            return
        }
        if mic == .authorized && speech == .notDetermined {
            inSetup = true
            SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async {
                self.inSetup = false
                self.setupGuide()
            }}
            return
        }
        let key = mic != .authorized ? "Microphone" : (speech != .authorized ? "SpeechRecognition" : "Accessibility")
        let check = NSAlert()
        check.messageText = "許可したらここに戻ってください"
        check.informativeText = note + "\nシステム設定 → プライバシーとセキュリティで変更できます。"
        check.addButton(withTitle:"許可を再確認")
        check.addButton(withTitle:"あとで")
        inSetup = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { [weak self] in
            guard let self = self, self.inSetup else { return }
            if key == "Accessibility" { self.permission() }
            self.openPrivacy(key)
        }
        let retry = check.runModal() == .alertFirstButtonReturn
        inSetup = false
        if retry { DispatchQueue.main.async { self.setupGuide() } }
    }
    func refresh() {
        let image = Bundle.main.url(forResource:icon, withExtension:"png").flatMap { NSImage(contentsOf:$0) }
        image?.size = NSSize(width:18, height:18)
        status.button?.image = image
        status.button?.imagePosition = .imageLeading
        status.button?.title = (image == nil ? "Q " : " ") + state
        status.button?.toolTip = "Quorra 0.8.0　クリックで録音・停止 ／ 右クリックで設定"
    }

    @objc func statusClick(_ button:NSStatusBarButton) {
        let event = NSApp.currentEvent
        let modifiers = event?.modifierFlags ?? []
        if event?.type == .rightMouseUp || modifiers.contains(.control) || modifiers.contains(.option) {
            showActions(button)
        } else {
            manual()
        }
    }

    func showActions(_ button:NSStatusBarButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title:String, _ action:Selector, _ available:Bool = true) {
            let item = NSMenuItem(title:title,action:action,keyEquivalent:"")
            item.target = self
            item.isEnabled = available
            menu.addItem(item)
        }
        let free = !recording && !measurement && panel == nil && !inSetup
        if free { add("音声入力　⌥⌘J",#selector(manual)) }
        if recording || panel != nil {
            add(panel != nil ? "次へ・確定" : "録音終了",#selector(manual),!finalizing)
            add("取り消し",#selector(cancel))
        }
        if enabled { add("ウェイク待機を停止",#selector(toggle),free) }
        add("設定…",#selector(settings),free)
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true && free {
            menu.addItem(.separator())
            add("初期設定…",#selector(setupGuide),!enabled)
            add("診断結果",#selector(diagnostics))
            add("直近の認識文・再コピー",#selector(reviewText))
            if !enabled { add("ウェイク待機を開始",#selector(toggle)) }
            add("選択文字を読み上げ",#selector(readSelection))
            add("マイクテスト",#selector(testMic),!enabled)
        }
        menu.addItem(.separator())
        add("Quorra を終了",#selector(quit))
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.height),in:button)
    }

    var panel: NSPanel?
    var pages = [String]()
    var page = 0
    var expiration: Timer?
    var releaseTimer: Timer?
    var elapsed: Timer?
    var idleMinutes:Int { prefs.object(forKey:"idleMinutes") == nil ? 5 : prefs.integer(forKey:"idleMinutes") }
    var previewSeconds:Int { max(10,min(600,prefs.object(forKey:"previewSeconds") as? Int ?? 45)) }
    var preview:Bool { prefs.object(forKey:"review") as? Bool ?? !(prefs.bool(forKey:"autoPaste")) }
    @objc func releaseNow() {
        guard !recording && !enabled && panel == nil && !measurement else { return }
        releaseTimer?.invalidate()
        recognizer = nil
        setState("解放済み")
    }
    func planRelease() {
        releaseTimer?.invalidate()
        guard !recording && !enabled && idleMinutes >= 0 else { return }
        if idleMinutes == 0 { recognizer = nil; return }
        releaseTimer = Timer.scheduledTimer(withTimeInterval:Double(idleMinutes * 60),repeats:false) { [weak self] _ in
            if let owner = self, !owner.recording && !owner.enabled { owner.recognizer = nil }
        }
    }
    func closePreview() {
        expiration?.invalidate()
        panel?.orderOut(nil)
        panel = nil
        pages.removeAll()
        page = 0
    }
    func displayPage() {
        expiration?.invalidate()
        panel?.orderOut(nil)
        let p = NSPanel(contentRect:NSRect(x:0,y:0,width:500,height:344),styleMask:[.nonactivatingPanel,.titled,.fullSizeContentView],backing:.buffered,defer:false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.hidesOnDeactivate = false
        p.level = .floating
        p.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        p.backgroundColor = NSColor(calibratedRed:0.125,green:0.125,blue:0.125,alpha:0.98)
        func label(_ value:String,_ y:CGFloat,_ height:CGFloat,_ size:CGFloat,_ accent:Bool) {
            let view = NSTextField(wrappingLabelWithString:value)
            view.font = NSFont.systemFont(ofSize:size,weight:accent ? .semibold : .regular)
            view.textColor = accent ? NSColor(srgbRed:1,green:0.8353,blue:0,alpha:1) : .white
            view.frame = NSRect(x:22,y:y,width:456,height:height)
            p.contentView?.addSubview(view)
        }
        label("Quorra    /    VOICE     ·     \(page+1) / \(pages.count)",300,24,14,true)
        let scroll = NSScrollView(frame:NSRect(x:22,y:60,width:456,height:232))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        let body = NSTextView(frame:scroll.contentView.bounds)
        body.isEditable = false
        body.isSelectable = false
        body.drawsBackground = false
        body.isVerticallyResizable = true
        body.autoresizingMask = [.width]
        body.textContainer?.widthTracksTextView = true
        body.textColor = .white
        body.font = .systemFont(ofSize:16)
        body.string = pages[page]
        scroll.documentView = body
        p.contentView?.addSubview(scroll)
        let next = page+1 < pages.count ? "次へ" : (paste ? "確定" : "コピー")
        label("Q または ⌃⌥F8 で" + next + "    ·    ⌃⌥F9 で取消    ·    \(previewSeconds) 秒",16,24,13,true)
        panel = p
        p.center()
        p.orderFrontRegardless()
        setState("確認 \(page+1)/\(pages.count)")
        let t = Timer(timeInterval:Double(previewSeconds),repeats:false) { [weak self] _ in self?.cancel() }
        expiration = t
        RunLoop.main.add(t,forMode:.common)
    }
    @objc func quickMode() {
        guard !measurement && !recording && panel == nil else { return }
        prefs.set(true,forKey:"autoPaste")
        prefs.set(false,forKey:"review")
        prefs.set(2,forKey:"pause")
        if !AXIsProcessTrusted() { permission() }
        setState(enabled ? "待機中" : "準備完了")
    }
    // Compare the original focused control, without reading its contents.
    var inputField: AXUIElement?
    var focusReport = "未確認"
    func attr(_ obj:AXUIElement,_ key:String) -> CFTypeRef? {
        var v:CFTypeRef?
        return AXUIElementCopyAttributeValue(obj,key as CFString,&v) == .success ? v : nil
    }
    func element(_ obj:AXUIElement,_ key:String) -> AXUIElement? {
        guard let raw = attr(obj,key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }
    func focusedField(_ app:NSRunningApplication?) -> AXUIElement? {
        guard paste, AXIsProcessTrusted(), let app = app,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { focusReport = "権限または前面アプリ"; return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.15)
        let window = element(ax,kAXFocusedWindowAttribute)
        var sources = [ax,AXUIElementCreateSystemWide()]
        if let w = window { sources.append(w) }
        focusReport = "フォーカス取得不可"
        for source in sources {
            var current = element(source,kAXFocusedUIElementAttribute)
            for _ in 0..<5 {
                guard let field = current else { break }
                var owner:pid_t = 0
                guard AXUIElementGetPid(field,&owner) == .success else { break }
                // A hosted web editor may live in a separate process. Require a
                // direct focus reference from the target and matching window.
                if owner != app.processIdentifier {
                    guard let w = window, let fw = element(field,kAXWindowAttribute),CFEqual(w,fw),
                          let direct = element(ax,kAXFocusedUIElementAttribute),CFEqual(direct,field) else {
                        focusReport = "別プロセス・所属未確認"; break
                    }
                }
                guard let role = attr(field,kAXRoleAttribute) as? String else { break }
                var sub:CFTypeRef?
                let status = AXUIElementCopyAttributeValue(field,kAXSubroleAttribute as CFString,&sub)
                guard status == .success || status == .noValue || status == .attributeUnsupported else { break }
                if role == "AXSecureTextField" || (sub as? String) == "AXSecureTextField" || attr(field,"AXProtectedContent") as? Bool == true {
                    focusReport = "保護された欄"; return nil
                }
                focusReport = role
                guard attr(field,kAXEnabledAttribute) as? Bool != false else { break }
                var writable:DarwinBoolean = false
                if ["AXTextArea","AXTextField","AXComboBox","AXSearchField"].contains(role) ||
                    attr(field,"AXEditable") as? Bool == true ||
                    (AXUIElementIsAttributeSettable(field,kAXSelectedTextAttribute as CFString,&writable) == .success && writable.boolValue) {
                    return field
                }
                if attr(field,kAXSelectedTextRangeAttribute) != nil {
                    let canSet = AXUIElementIsAttributeSettable(field,kAXValueAttribute as CFString,&writable) == .success && writable.boolValue
                    let caret = attr(field,"AXInsertionPointLineNumber") != nil
                    let focused = attr(field,kAXFocusedAttribute) as? Bool == true
                    if QEditor(canSet ? 1:0,caret ? 1:0,focused ? 1:0,role == "AXStaticText" ? 1:0) != 0 {
                        focusReport = role + "・カーソル確認"
                        return field
                    }
                }
                guard let next = element(field,kAXFocusedUIElementAttribute), !CFEqual(next,field) else { break }
                current = next
            }
        }
        return nil
    }
    var browserReport = "対象外"
    func isChrome(_ app:NSRunningApplication) -> Bool {
        let id = app.bundleIdentifier ?? ""
        return id == "com.google.Chrome" || id.hasPrefix("com.google.Chrome.")
    }
    // Warm up Chrome's accessibility tree before the first hotkey.
    // Do not cache editor references or read user text in the background.
    private var activationSerial = 0
    private var chromeWarmup = "未実施"
    private var preparedChrome: NSRunningApplication?
    @objc private func frontChanged(_ event:Notification) {
        prepareFrontBrowser()
    }
    private func prepareFrontBrowser() {
        activationSerial += 1
        let ticket = activationSerial
        guard paste, AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication, isChrome(app) else { return }
        if let previous = preparedChrome, !previous.isTerminated, previous.processIdentifier == app.processIdentifier { return }
        chromeWarmup = "準備中"
        for delay in [0.0,0.35,1.2,2.5] {
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                guard let self = self, self.activationSerial == ticket,
                      !app.isTerminated, self.paste, AXIsProcessTrusted(),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
                if let ready = self.preparedChrome, !ready.isTerminated, ready.processIdentifier == app.processIdentifier { return }
                let ax = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(ax,0.10)
                let rc = AXUIElementSetAttributeValue(ax,"AXEnhancedUserInterface" as CFString,kCFBooleanTrue)
                let hasWindow = self.element(ax,kAXFocusedWindowAttribute) != nil
                let hasFocus = self.element(ax,kAXFocusedUIElementAttribute) != nil
                self.chromeWarmup = "AX " + String(rc.rawValue) + (hasFocus ? "・フォーカスあり" : "・準備待ち")
                if rc == .success && hasWindow && hasFocus {
                    self.preparedChrome = app
                }
            }
        }
    }
    func captureFocus() {
        browserReport = target.map { isChrome($0) ? "Chrome " + chromeWarmup : "対象外" } ?? "対象なし"
        inputField = focusedField(target)
        guard inputField == nil, paste, AXIsProcessTrusted(), let app = target,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              focusReport != "保護された欄" else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        if isChrome(app) {
            let result = AXUIElementSetAttributeValue(ax,"AXEnhancedUserInterface" as CFString,kCFBooleanTrue)
            browserReport += " / 再要求 " + String(result.rawValue)
        } else if ["com.microsoft.edgemac","com.brave.Browser","company.thebrowser.Browser"].contains(app.bundleIdentifier ?? "") || app.bundleURL.map({ FileManager.default.fileExists(atPath:$0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) }) == true {
            _ = AXUIElementSetAttributeValue(ax,"AXManualAccessibility" as CFString,kCFBooleanTrue)
        }
        let win = element(ax,kAXFocusedWindowAttribute)
        let extended = isChrome(app) && win != nil
        let activation = activationSerial
        let initialFocus = element(ax,kAXFocusedUIElementAttribute)
        let initialRole = initialFocus.flatMap { attr($0,kAXRoleAttribute) as? String }
        let delayLimit = extended ? 1.2 : 0.45
        let ticket = generation
        let start = ProcessInfo.processInfo.systemUptime
        func retry(_ left:Int) {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.06) { [weak self] in
                guard let self = self, self.generation == ticket, self.recording, !self.finalizing,
                      self.inputField == nil, ProcessInfo.processInfo.systemUptime - start < delayLimit,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
                if let old = win {
                    guard let now = self.attr(ax,kAXFocusedWindowAttribute), CFEqual(old,now) else { return }
                }
                let age = ProcessInfo.processInfo.systemUptime - start
                if extended {
                    let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.leftMouseDown)
                    let key = CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown)
                    guard QRetryFocus(age,click,key,self.activationSerial == activation ? 1:0) != 0 else {
                        self.focusReport = "入力先変更の可能性"; return
                    }
                    if let first = initialFocus, let role = initialRole, !["AXWindow","AXWebArea","AXGroup","AXApplication","AXScrollArea","AXUnknown"].contains(role),
                       let now = self.element(ax,kAXFocusedUIElementAttribute), !CFEqual(first,now) { return }
                }
                self.inputField = self.focusedField(app)
                if self.inputField != nil && extended { self.browserReport += " / 再取得成功" }
                if self.inputField == nil && left > 1 && self.focusReport != "保護された欄" { retry(left-1) }
            }
        }
        retry(extended ? 18 : 4)
    }
    func setState(_ s: String) { state = s; refresh() }
    @objc func permission() { let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary; _ = AXIsProcessTrustedWithOptions(opts) }
    var measurement = false
    var peak: Float = 0
    var buffers = 0
    var detail = "未実施"
    func message(_ title:String, _ body:String) {
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle:"閉じる")
        alert.runModal()
    }
    func fail(_ title:String, _ body:String) {
        stop()
        enabled = false
        recording = false
        detail = body
        setState("要確認")
        message(title,body)
    }
    @objc func diagnostics() {
        let mic = AVCaptureDevice.authorizationStatus(for:.audio) == .authorized
        let speech = SFSpeechRecognizer.authorizationStatus() == .authorized
        let check = recognizer ?? SFSpeechRecognizer(locale:Locale(identifier:"ja-JP"))
        let local = check?.supportsOnDeviceRecognition == true
        let ready = check?.isAvailable == true
        func flag(_ value:Bool) -> String { value ? "○" : "×" }
        let lines: [String] = registration + ["ブラウザ  " + browserReport, "入力先  " + focusReport, "貼付  " + pasteReport, "受信  " + lastKey, "録音  " + lastStart, "長押し  " + flag(holdMode), "アクセシビリティ  " + flag(AXIsProcessTrusted()), "状態  " + state, "マイク許可  " + flag(mic), "音声認識許可  " + flag(speech), "日本語の端末内認識  " + flag(local), "認識サービス利用可  " + flag(ready), "直近の結果  " + detail, "音声入力  " + copyReport]
        message("Quorra 0.8.0 診断", lines.joined(separator:"\n"))
    }
    func microphone(_ completion:@escaping () -> Void) {
        stop()
        let ticket = generation
        setState("マイク確認")
        let answer: (Bool) -> Void = { ok in
            DispatchQueue.main.async {
                guard self.generation == ticket else { return }
                if ok { completion() }
                else { self.fail("マイクを使用できません","システム設定 → プライバシーとセキュリティ → マイクで Quorra を許可してください。") }
            }
        }
        if AVCaptureDevice.authorizationStatus(for:.audio) == .notDetermined {
            NSApp.activate(ignoringOtherApps:true)
            AVCaptureDevice.requestAccess(for:.audio,completionHandler:answer)
        } else { answer(AVCaptureDevice.authorizationStatus(for:.audio) == .authorized) }
    }
    func authorize(_ completion: @escaping () -> Void) {
        microphone {
            self.setState("認識確認")
            let ticket = self.generation
            let answer: (SFSpeechRecognizerAuthorizationStatus) -> Void = { result in
                DispatchQueue.main.async {
                    guard self.generation == ticket else { return }
                    if result == .authorized { completion() }
                    else { self.fail("音声認識を使用できません","システム設定 → プライバシーとセキュリティ → 音声認識で Quorra を許可してください。") }
                }
            }
            let current = SFSpeechRecognizer.authorizationStatus()
            if current == .notDetermined { NSApp.activate(ignoringOtherApps:true); SFSpeechRecognizer.requestAuthorization(answer) }
            else { answer(current) }
        }
    }
    @objc func testMic() {
        guard !recording && !measurement else { NSSound.beep(); return }
        enabled = false
        microphone {
            self.measurement = true
            self.buffers = 0
            self.peak = 0
            let ticket = self.generation
            let node = self.engine.inputNode
            let format = node.outputFormat(forBus:0)
            guard format.sampleRate > 0 && format.channelCount > 0 && format.commonFormat == .pcmFormatFloat32 else {
                self.fail("入力形式を確認してください","システム設定 → サウンド → 入力で内蔵マイクを選んでください。"); return
            }
            node.installTap(onBus:0,bufferSize:1024,format:nil) { buffer,_ in
                guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
                var maxLevel: Float = 0
                for i in 0..<Int(buffer.frameLength) { maxLevel = max(maxLevel,abs(data[0][i])) }
                let level = maxLevel
                DispatchQueue.main.async {
                    guard self.generation == ticket else { return }
                    self.buffers += 1
                    self.peak = max(self.peak,level)
                    if self.buffers % 5 == 0 { self.status.button?.title = " テスト " + String(repeating:"▮", count:min(8,Int(min(level,1)*80))) }
                }
            }
            self.tap = true
            do { self.engine.prepare(); try self.engine.start() }
            catch { self.fail("マイク開始エラー",error.localizedDescription); return }
            self.setState("話してください")
            DispatchQueue.main.asyncAfter(deadline:.now()+5) {
                guard self.generation == ticket else { return }
                self.stop()
                self.setState("停止中")
                let result = self.buffers == 0 ? "入力データなし" : (self.peak < 0.001 ? "ほぼ無音" : "音の入力あり")
                self.detail = result + String(format:"（ピーク %.3f）",self.peak)
                self.message(self.detail, self.peak < 0.001 ? "システム設定 → サウンド → 入力で、内蔵マイクと入力音量をご確認ください。" : "マイクに音が入りました。次に「音声入力」を試してください。")
            }
        }
    }
    @objc func toggle() { guard !measurement && !recording else { return }; if enabled { enabled = false; cancel() } else { authorize { self.enabled = true; self.start(false) } } }
    @objc func manual() { guard !inSetup, NSApp.modalWindow == nil, !measurement else { return }; if panel != nil {
            if page + 1 < pages.count { page += 1; displayPage() }
            else { closePreview(); deliver() }
            return
        }
        if recording { finish(); return }; let app = NSWorkspace.shared.frontmostApplication; authorize { self.target = app; self.start(true) } }
    func stop(keepWatch:Bool = false) { if pendingPaste { pasteID += 1; pendingPaste = false; pasteReport = "新しい操作で取消" }; if !keepWatch { clearWatch() }; elapsed?.invalidate(); measurement = false; generation += 1; finalizing = false; limitTimer?.invalidate(); limitTimer = nil; timer?.invalidate(); timer = nil; engine.stop(); if tap { engine.inputNode.removeTap(onBus: 0); tap = false }; request?.endAudio(); task?.cancel(); request = nil; task = nil }
    func start(_ capture: Bool, holding:Bool = false) {
        stop(keepWatch:holding); recording = capture; text = ""
        if capture {
            captureFocus()
            markParts = []
            recent = ""
            updates = 0
            usedPartial = true
            copyReport = "未確定"
        }
        releaseTimer?.invalidate()
        if recognizer?.isAvailable != true { recognizer = SFSpeechRecognizer(locale:Locale(identifier:"ja-JP")) }
        guard let r = recognizer else { fail("日本語の認識を初期化できません","日本語の音声入力設定を確認してください。"); return }
        guard r.supportsOnDeviceRecognition else { fail("日本語の端末内認識が利用できません","システム設定 → キーボード → 音声入力で日本語の設定を確認してください。クラウドへの送信は行いません。"); return }
        guard r.isAvailable else { fail("認識サービスが利用できません","他の音声入力を停止して再度お試しください。"); return }
        detail = "認識開始"
        let req = SFSpeechAudioBufferRecognitionRequest(); req.requiresOnDeviceRecognition = true; req.shouldReportPartialResults = true; request = req
        req.addsPunctuation = capture && prefs.bool(forKey:"punctuate")
        if capture && prefs.bool(forKey:"spokenMarks") { req.contextualStrings = DictationMarks.hints }
        let node = engine.inputNode; let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0 && format.channelCount > 0 else { fail("入力デバイスが利用できません","サウンドの入力設定を確認してください。"); return }
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in req.append(buffer) }; tap = true
        let g = generation
        task = r.recognitionTask(with: req) { [weak self] result, error in DispatchQueue.main.async {
            guard let self = self, self.generation == g else { return }
            if let result = result {
                let value = result.bestTranscription.formattedString.trimmingCharacters(in:.whitespacesAndNewlines)
                if self.recording {
                    self.updates += 1
                    if !value.isEmpty {
                        self.markParts = []
                        if result.isFinal && self.prefs.bool(forKey:"spokenMarks") && result.bestTranscription.formattedString == value {
                            self.markParts = result.bestTranscription.segments.map { DictationMarks.Part(range:$0.substringRange,start:$0.timestamp,duration:$0.duration) }
                        }
                    }
                    if result.isFinal && !value.isEmpty { self.usedPartial = false }
                    if !value.isEmpty && value != self.text { self.text = value; self.status.button?.toolTip = "録音中  " + String(value.count) + "字"; if self.holdWatch == nil && self.pause > 0 && !self.finalizing { self.schedule(Double(self.pause)) } }
                    if result.isFinal { self.complete(); return }
                } else if value.localizedCaseInsensitiveContains(self.wake) {
                    self.target = NSWorkspace.shared.frontmostApplication; NSSound.beep(); self.start(true); return
                }
            }
            if let failure = error, self.recording && self.text.isEmpty {
                let err = failure as NSError
                self.fail("認識エラー",err.domain + " " + String(err.code) + " " + err.localizedDescription)
                return
            }
            if error != nil && !self.recording { self.stop(); self.enabled = false; self.setState("認識停止・再開してください"); return }
            if error != nil || result?.isFinal == true {
                if self.recording { if error != nil && self.text.isEmpty { self.stop(); self.recording = false; self.enabled = false; self.setState("認識できませんでした") } else { self.complete() } } else if self.enabled { self.stop(); self.setState("再待機中"); let next = self.generation; DispatchQueue.main.asyncAfter(deadline: .now()+1) { if self.enabled && self.generation == next { self.start(false) } } }
            }
        } }
        do { engine.prepare(); try engine.start(); if capture { lastStart = "録音開始済み" }; setState(capture ? "録音中" : "待機中"); if capture {
            let began = ProcessInfo.processInfo.systemUptime
            let clock = Timer(timeInterval:1,repeats:true) { [weak self] _ in
                guard let owner = self, owner.generation == g, !owner.finalizing else { return }
                let secs = Int(ProcessInfo.processInfo.systemUptime - began)
                owner.status.button?.title = " ● " + String(secs) + "/" + String(owner.limit) + "秒"
            }
            elapsed = clock
            RunLoop.main.add(clock,forMode:.common)
            let t = Timer(timeInterval:Double(limit), repeats:false) { [weak self] _ in self?.finish() }
            limitTimer = t
            RunLoop.main.add(t, forMode:.common)
        } } catch { fail("録音開始エラー",error.localizedDescription) }
    }
    func schedule(_ seconds: Double) { timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish() } }
    @objc func finish() {
        guard recording && !finalizing else { return }
        clearWatch()
        finalizing = true
        timer?.invalidate()
        limitTimer?.invalidate()
        engine.stop()
        if tap { engine.inputNode.removeTap(onBus:0); tap = false }
        request?.endAudio()
        setState("変換中")
        let g = generation
        DispatchQueue.main.asyncAfter(deadline:.now() + (text.isEmpty ? 6.0 : 3.0)) { [weak self] in
            guard let self = self, self.generation == g else { return }
            self.complete()
        }
    }
    var markParts:[DictationMarks.Part] = []
    var recent = ""
    var updates = 0
    var usedPartial = false
    var copyReport = "未実施"

    func writeVerified(_ value:String) -> Bool {
        guard !value.isEmpty else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(value, forType:.string) else { return false }
        return board.string(forType:.string) == value
    }

    @objc func testCopy() {
        guard !recording && !measurement else { NSSound.beep(); return }
        let ok = writeVerified("Quorra コピー確認")
        message(ok ? "コピー確認済み" : "書き込み失敗",
                ok ? "テキストエディットで ⌘V を押し「Quorra コピー確認」が入るか確認してください。" : "クリップボードに書き込めませんでした。")
    }

    @objc func reviewText() {
        guard !recording && !measurement else { NSSound.beep(); return }
        guard !recent.isEmpty else { message("認識文なし",copyReport); return }
        let value = recent
        let alert = NSAlert()
        alert.messageText = "直近の認識文"
        alert.informativeText = copyReport
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:340,height:144))
        scroll.hasVerticalScroller = true
        let field = NSTextView(frame:scroll.contentView.bounds)
        field.isEditable = false
        field.isSelectable = true
        field.isVerticallyResizable = true
        field.autoresizingMask = [.width]
        field.textContainer?.widthTracksTextView = true
        field.string = value
        scroll.documentView = field
        alert.accessoryView = scroll
        alert.addButton(withTitle:"再コピー")
        alert.addButton(withTitle:"閉じる")
        NSApp.activate(ignoringOtherApps:true)
        if alert.runModal() == .alertFirstButtonReturn {
            let ok = writeVerified(value)
            copyReport = ok ? "再コピー確認済み" : "再コピー失敗"
            message(copyReport,ok ? "入力欄で ⌘V を押してください。" : "認識文を選択して手動でコピーできます。")
        }
    }

    func complete() {
        guard recording else { return }
        let value = DictationMarks.render(text,parts:markParts,commands:prefs.bool(forKey:"spokenMarks"),period:prefs.bool(forKey:"endPeriod"))
        markParts = []
        stop()
        recording = false
        text = ""
        planRelease()
        guard value.count <= 12000 else { cancel(); setState("文字数超過"); return }
        if preview && !value.isEmpty {
            text = value
            var remaining = value[...]
            pages = []
            while !remaining.isEmpty {
                let chunk = remaining.prefix(240)
                pages.append(String(chunk))
                remaining = remaining.dropFirst(chunk.count)
            }
            page = 0
            displayPage()
            return
        }
        text = value
        deliver()
    }
    var pasteReport = "未実施"
    var pasteID = 0
    var pendingPaste = false
    func pasteStatus(_ reason:String) {
        pendingPaste = false
        pasteReport = reason
        if !enabled && !recording && panel == nil { setState(reason) }
    }
    func insertAfterRelease(_ app:NSRunningApplication, _ original:AXUIElement,
                            _ value:String, _ change:Int, _ id:Int, _ until:TimeInterval) {
        guard id == pasteID, pendingPaste else { return }
        guard !recording, panel == nil, paste, NSApp.modalWindow == nil else {
            pasteStatus("貼付中止・操作変更"); return
        }
        let current = focusedField(app)
        let fieldState:Int32 = current.map { CFEqual($0,original) ? 1 : -1 } ?? 0
        let sameApp = !app.isTerminated && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
        let modifiers = NSEvent.modifierFlags.intersection([.command,.option,.control,.shift])
        let held = !modifiers.isEmpty || !downKeys.isEmpty
        let result = QPasteGate(AXIsProcessTrusted() ? 1 : 0, sameApp ? 1 : 0,
            NSPasteboard.general.changeCount == change ? 1 : 0, held ? 1 : 0,
            fieldState, ProcessInfo.processInfo.systemUptime >= until ? 1 : 0)
        switch result {
        case 1:
            DispatchQueue.main.asyncAfter(deadline:.now()+0.05) { [weak self] in
                self?.insertAfterRelease(app,original,value,change,id,until)
            }
            return
        case -1: pasteStatus("アクセシビリティ要許可"); return
        case -2: pasteStatus("貼付中止・アプリ変更"); return
        case -3: pasteStatus("貼付中止・コピー変更"); return
        case -4: pasteStatus("貼付中止・入力欄変更"); return
        case -5: pasteStatus("コピー済・キー解放待ち終了"); return
        case 0: break
        default: pasteStatus("コピー済・入力欄を確認できません"); return
        }
        let attr = kAXSelectedTextAttribute as CFString
        var writable:DarwinBoolean = false
        let direct = !isChrome(app) && AXUIElementIsAttributeSettable(original,attr,&writable) == .success && writable.boolValue
        guard let check = focusedField(app), CFEqual(check,original),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              NSPasteboard.general.changeCount == change else {
            pasteStatus("貼付中止・入力先かコピー変更"); return
        }
        if direct {
            let status = AXUIElementSetAttributeValue(original,attr,value as CFString)
            if status == .success { pasteStatus("直接入力済"); return }
            // Only explicit rejection permits fallback; a timeout may have inserted text.
            if status != .attributeUnsupported && status != .notImplemented && status != .illegalArgument {
                pasteStatus("入力結果未確認（AX \(status.rawValue)）"); return
            }
        }
        guard CGPreflightPostEventAccess(), let field = focusedField(app), CFEqual(field,original),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
              NSPasteboard.general.changeCount == change,
              NSEvent.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
              let down = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:9,keyDown:false) else {
            pasteStatus("コピー済・⌘V送信不可"); return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
        pasteStatus("⌘V送信済・反映未確認")
    }
    func deliver() {
        let app = target
        let value = text
        recent = value
        text = ""
        let ok = writeVerified(value)
        let stateLabel = value.isEmpty ? "認識文なし" : (ok ? "コピー済み" : "コピー失敗")
        let kind = value.isEmpty ? "" : (usedPartial ? "途中結果" : "確定結果")
        copyReport = "\(stateLabel) \(kind) \(value.count)字（認識更新 \(updates)回）"
        detail = stateLabel
        let original = inputField
        inputField = nil
        let change = NSPasteboard.general.changeCount
        pasteID += 1
        pendingPaste = false
        if enabled { start(false) } else { setState(stateLabel) }
        guard ok, paste else { pasteReport = stateLabel; return }
        guard AXIsProcessTrusted() else { pasteStatus("アクセシビリティ要許可"); return }
        guard let app = app, let original = original else {
            pasteStatus("コピー済・入力先未確認"); return
        }
        pendingPaste = true
        pasteReport = "キー解放待ち"
        let ticket = pasteID
        let until = ProcessInfo.processInfo.systemUptime + 3
        DispatchQueue.main.asyncAfter(deadline:.now()+0.10) { [weak self] in
            self?.insertAfterRelease(app,original,value,change,ticket,until)
        }
    }
    @objc func cancel() { if recording || panel != nil { copyReport = "キャンセル" }
        closePreview()
        text = ""
        inputField = nil
        stop()
        recording = false
        planRelease()
        if enabled { start(false) } else { setState("停止中") } }
    @objc func settings() {
        guard !recording && !measurement && panel == nil else { return }
        let was = enabled
        enabled = false
        stop()
        setState("設定")
        let alert = NSAlert()
        alert.messageText = "音声入力の設定"
        alert.informativeText = "Quorra    /    ⌥⌘J または ⌃⌥F8 で録音・確定　 ⌃⌥F9 で取消"
        let box = NSView(frame:NSRect(x:0,y:0,width:476,height:432))
        func label(_ title:String,_ y:CGFloat) {
            let l = NSTextField(labelWithString:title)
            l.frame = NSRect(x:0,y:y+3,width:213,height:22)
            box.addSubview(l)
        }
        func row(_ title:String,_ control:NSView,_ y:CGFloat) {
            label(title,y)
            control.frame = NSRect(x:216,y:y,width:258,height:28)
            box.addSubview(control)
        }
        func number(_ title:String,_ y:CGFloat,_ unit:String) -> NSTextField {
            label(title,y)
            let n = NSTextField(string:"")
            n.frame = NSRect(x:219,y:y+2,width:74,height:24)
            n.alignment = .right
            box.addSubview(n)
            let suffix = NSTextField(labelWithString:unit)
            suffix.textColor = .secondaryLabelColor
            suffix.frame = NSRect(x:302,y:y+2,width:172,height:22)
            box.addSubview(suffix)
            return n
        }
        func popup(_ values:[String]) -> NSPopUpButton {
            let p = NSPopUpButton(frame:.zero,pullsDown:false)
            p.addItems(withTitles:values)
            return p
        }
        let press = popup(["もう一度押して停止","押している間だけ録音"])
        row("ショートカットの録音方法",press,400)
        let duration = number("最大録音時間（無音を含む）",365,"秒  （10〜600）")
        let timeout = number("プレビューの表示時間",330,"秒  （10〜600）")
        let model = popup(["指定時間後に解放","変換後すぐ解放","終了まで保持"])
        row("Apple 音声認識",model,290)
        let minutes = number("最後の変換から解放まで",256,"分  （1〜120）")
        let flow = popup(["プレビューして入力","プレビューしてコピー","すぐに自動貼り付け","すぐにコピー"])
        row("出力方法",flow,216)
        let delay = popup(pauses.map { $0 == 0 ? "オフ" : String($0)+" 秒" })
        row("自動停止（認識文の変化なし）",delay,182)
        let word = NSTextField(string:wake)
        row("ウェイクワード",word,148)
        label("メニューバーのアイコン",111)
        let choices = NSSegmentedControl(labels:["Q Voice","Mic","Wave"],trackingMode:.selectOne,target:nil,action:nil)
        choices.frame = NSRect(x:0,y:56,width:474,height:52)
        choices.segmentDistribution = .fillEqually
        for (i,name) in icons.enumerated() {
            if let file = Bundle.main.url(forResource:name,withExtension:"png"), let img = NSImage(contentsOf:file) {
                img.size = NSSize(width:24,height:24)
                choices.setImage(img,forSegment:i)
            }
        }
        box.addSubview(choices)
        func check(_ title:String,_ x:CGFloat,_ width:CGFloat,_ tip:String) -> NSButton {
            let b = NSButton(checkboxWithTitle:title,target:nil,action:nil)
            b.frame = NSRect(x:x,y:26,width:width,height:24)
            b.toolTip = tip
            box.addSubview(b)
            return b
        }
        let auto = check("句読点の自動挿入",0,163,"Appleの端末内認識に句読点の追加を依頼します。")
        let marks = check("音声で記号入力",165,150,"てん・まる・改行・はてな・びっくりマーク")
        let period = check("文末に句点を追加",319,156,"句読点のない文末に「。」を補います。")
        let note = NSTextField(labelWithString:"「てん」「まる」「改行」は前後に間を置くか「記号まる」のように発声")
        note.font = NSFont.systemFont(ofSize:11)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x:0,y:0,width:474,height:22)
        box.addSubview(note)
        func fill(_ defaults:Bool) {
            auto.state = defaults || prefs.bool(forKey:"punctuate") ? .on : .off
            marks.state = defaults || prefs.bool(forKey:"spokenMarks") ? .on : .off
            period.state = !defaults && prefs.bool(forKey:"endPeriod") ? .on : .off
            press.selectItem(at:(defaults || holdMode) ? 1 : 0)
            duration.integerValue = defaults ? 30 : limit
            timeout.integerValue = defaults ? 45 : previewSeconds
            minutes.integerValue = defaults || idleMinutes <= 0 ? 5 : idleMinutes
            model.selectItem(at: defaults || idleMinutes > 0 ? 0 : (idleMinutes == 0 ? 1 : 2))
            flow.selectItem(at:defaults ? 2 : (preview ? (paste ? 0 : 1) : (paste ? 2 : 3)))
            delay.selectItem(at:defaults ? 0 : (pauses.firstIndex(of:pause) ?? 0))
            word.stringValue = defaults ? "クオラ" : wake
            choices.selectedSegment = defaults ? 0 : (icons.firstIndex(of:icon) ?? 0)
        }
        fill(false)
        alert.accessoryView = box
        alert.addButton(withTitle:"保存")
        alert.addButton(withTitle:"キャンセル")
        alert.addButton(withTitle:"初期値に戻す")
        alert.addButton(withTitle:"初期設定…")
        NSApp.activate(ignoringOtherApps:true)
        while true {
            let response = alert.runModal()
            if response.rawValue == 1003 { DispatchQueue.main.async { self.setupGuide() }; return }
            if response == .alertThirdButtonReturn { fill(true); continue }
            guard response == .alertFirstButtonReturn else { break }
            let key = word.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            let m = Int(minutes.stringValue) ?? 0
            guard let d = Int(duration.stringValue), (10...600).contains(d),
                  let t = Int(timeout.stringValue), (10...600).contains(t),
                  model.indexOfSelectedItem != 0 || (1...120).contains(m),
                  icons.indices.contains(choices.selectedSegment), !key.isEmpty else {
                alert.informativeText = "時間は範囲内の整数で指定し、ウェイクワードを入力してください。"
                continue
            }
            prefs.set(auto.state == .on,forKey:"punctuate")
            prefs.set(marks.state == .on,forKey:"spokenMarks")
            prefs.set(period.state == .on,forKey:"endPeriod")
            let i = flow.indexOfSelectedItem
            prefs.set(i < 2,forKey:"review")
            prefs.set(i == 0 || i == 2,forKey:"autoPaste")
            prefs.set(d,forKey:"limit")
            prefs.set(t,forKey:"previewSeconds")
            prefs.set(model.indexOfSelectedItem == 0 ? m : (model.indexOfSelectedItem == 1 ? 0 : -1),forKey:"idleMinutes")
            prefs.set(press.indexOfSelectedItem == 1,forKey:"holdToTalk")
            prefs.set(pauses[delay.indexOfSelectedItem],forKey:"pause")
            prefs.set(key,forKey:"wake")
            prefs.set(icons[choices.selectedSegment],forKey:"icon")
            if paste && !AXIsProcessTrusted() { permission() }
            break
        }
        if was { enabled = true; start(false) } else { setState("停止中"); planRelease() }
    }
    @objc func readSelection() { guard let app = NSWorkspace.shared.frontmostApplication else { return }; let ax = AXUIElementCreateApplication(app.processIdentifier); var focused: CFTypeRef?; guard AXUIElementCopyAttributeValue(ax,kAXFocusedUIElementAttribute as CFString,&focused) == .success, let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return }; var selected: CFTypeRef?; guard AXUIElementCopyAttributeValue(f as! AXUIElement,kAXSelectedTextAttribute as CFString,&selected) == .success, let s = selected as? String, !s.isEmpty else { return }; enabled = false; cancel(); let u = AVSpeechUtterance(string: String(s.prefix(500))); u.voice = AVSpeechSynthesisVoice(language:"ja-JP"); speaker.speak(u) }
    @objc func quit() { QUninstall(); stop(); NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
