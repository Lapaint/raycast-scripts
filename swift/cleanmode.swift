// 청소 모드: 모든 모니터 검정 + 키보드 차단 + 중앙 타이머
// 빌드: swiftc -O cleanmode.swift -o ~/.local/bin/cleanmode
import Cocoa

// ===== 설정 =====
let duration: TimeInterval = 60                     // 타이머(초)
let exitKeyCode: Int64 = 8                          // 해제 키: C
let exitFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand] // ⌃⌥⌘
let lastExitFile = "/tmp/cleanmode.lastexit"
// ================

final class AppDelegate: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    var label: NSTextField!
    var timer: Timer?
    var endDate = Date()
    let startDate = Date()
    var tap: CFMachPort?
    var finished = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else {
            fputs("손쉬운 사용(Accessibility) 권한이 필요합니다.\n", stderr)
            exit(1)
        }
        setupTap()
        setupWindows()
        setupSleepWatchers()

        endDate = Date().addingTimeInterval(duration)
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
    }

    // 키보드 + 미디어/밝기 키 차단
    func setupTap() {
        let types: [UInt64] = [
            UInt64(CGEventType.keyDown.rawValue),
            UInt64(CGEventType.keyUp.rawValue),
            UInt64(CGEventType.flagsChanged.rawValue),
            14 // NX_SYSDEFINED (볼륨·밝기 등 특수키)
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1) }

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            let app = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = app.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            if type == .keyDown {
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                let f = event.flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift])
                if code == exitKeyCode && f == exitFlags {
                    DispatchQueue.main.async { app.finish() }
                }
            }
            // 전원 버튼 감지 (특수키 이벤트 중 전원 키)
            if type.rawValue == 14, let ns = NSEvent(cgEvent: event) {
                let subtype = Int(ns.subtype.rawValue)
                let keyCode = (ns.data1 & 0xFFFF0000) >> 16
                let isDown = ((ns.data1 & 0xFF00) >> 8) == 0x0A
                if ProcessInfo.processInfo.environment["CLEANMODE_DEBUG"] != nil {
                    fputs("sysdefined subtype=\(subtype) key=\(keyCode) down=\(isDown)\n", stderr)
                }
                // 전원 버튼: 이 맥북은 subtype 16 (구형 대비 1, 8+key6도 유지)
                // 실행 직후 1초는 무시 (오작동 방지)
                let armed = Date().timeIntervalSince(app.startDate) > 1.0
                if armed && (subtype == 16 || subtype == 1 || (subtype == 8 && keyCode == 6 && isDown)) {
                    DispatchQueue.main.async { app.finish() }
                }
            }
            return nil // 전부 삼킴
        }

        guard let t = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            fputs("이벤트 탭 생성 실패 (권한 확인)\n", stderr)
            exit(1)
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    // 모든 모니터를 검정 창으로 덮기
    func setupWindows() {
        NSApp.setActivationPolicy(.accessory)
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                             backing: .buffered, defer: false)
            w.setFrame(screen.frame, display: true)
            w.level = .screenSaver
            w.backgroundColor = .black
            w.isOpaque = true
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isReleasedWhenClosed = false

            if screen == NSScreen.main {
                let l = NSTextField(labelWithString: "")
                l.font = .monospacedDigitSystemFont(ofSize: 140, weight: .light)
                l.textColor = NSColor(white: 0.35, alpha: 1)
                l.alignment = .center
                l.translatesAutoresizingMaskIntoConstraints = false
                w.contentView!.addSubview(l)
                NSLayoutConstraint.activate([
                    l.centerXAnchor.constraint(equalTo: w.contentView!.centerXAnchor),
                    l.centerYAnchor.constraint(equalTo: w.contentView!.centerYAnchor)
                ])
                label = l
            }
            w.orderFrontRegardless()
            windows.append(w)
        }
        windows.first?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.hide()
    }

    // 전원 버튼(화면 잠금/잠자기) 감지 → 해제
    func setupSleepWatchers() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.finish() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.finish() }
    }

    func tick() {
        let remain = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        label?.stringValue = String(format: "%d:%02d", remain / 60, remain % 60)
        if remain == 0 { finish() }
    }

    func finish() {
        guard !finished else { return }
        finished = true
        timer?.invalidate()
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        FileManager.default.createFile(atPath: lastExitFile, contents: nil)
        NSCursor.unhide()
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
