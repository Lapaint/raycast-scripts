// SD카드 가져오기 진행도를 상단바에 표시 (import-sd.sh가 자동으로 실행함)
// 빌드: swiftc -O sdprogress.swift -o ~/.local/bin/sdprogress
// 사용: sdprogress <상태파일> <import-sd.sh의 PID>
import Cocoa

// import-sd.sh가 쓰는 "키=값" 상태 파일을 읽는다. 쓰는 도중이면(end=1이 없으면) nil
func readState(_ path: String) -> [String: String]? {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    var dict: [String: String] = [:]
    for line in text.components(separatedBy: "\n") {
        guard let eq = line.range(of: "=") else { continue }
        dict[String(line[..<eq.lowerBound])] = String(line[eq.upperBound...])
    }
    return dict["end"] == "1" ? dict : nil
}

func fileSize(_ path: String) -> Double {
    guard !path.isEmpty,
          let attrs = try? FileManager.default.attributesOfItem(atPath: path),
          let size = attrs[.size] as? NSNumber else { return 0 }
    return size.doubleValue
}

func gigabytes(_ bytes: Double) -> String {
    return String(format: "%.1fGB", bytes / 1_000_000_000)
}

func remainText(_ seconds: Double) -> String {
    if seconds < 60 { return "1분 미만" }
    let minutes = Int((seconds / 60).rounded(.up))
    if minutes < 60 { return "\(minutes)분" }
    return "\(minutes / 60)시간 \(minutes % 60)분"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let statePath: String
    let pid: pid_t
    var statusItem: NSStatusItem!
    var timer: Timer?
    let menu = NSMenu()
    let countItem = NSMenuItem(title: "준비 중", action: nil, keyEquivalent: "")
    let timeItem = NSMenuItem(title: "남은 시간 계산 중", action: nil, keyEquivalent: "")
    let fileItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let stopItem = NSMenuItem(title: "중단", action: #selector(AppDelegate.stopImport), keyEquivalent: "")

    var samples: [(time: TimeInterval, bytes: Double)] = []
    var shownBytes: Double = 0      // 숫자가 뒤로 가지 않게
    var stopping = false
    var finished = false
    var resultSeen = false

    init(statePath: String, pid: pid_t) {
        self.statePath = statePath
        self.pid = pid
        super.init()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)
        setTitle("💾 0%")

        menu.autoenablesItems = false
        menu.delegate = self
        for item in [countItem, timeItem, fileItem] {
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        stopItem.target = self
        menu.addItem(stopItem)
        statusItem.menu = menu

        tick()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)   // 메뉴를 펼친 동안에도 갱신
        timer = t
    }

    func setTitle(_ text: String) {
        statusItem.button?.title = text
    }

    func tick() {
        guard !finished else { return }
        // PID를 먼저 확인하고 파일을 읽어야, 끝나는 순간의 결과를 놓치지 않는다
        let alive = kill(pid, 0) == 0
        let state = readState(statePath)

        if let s = state, let phase = s["phase"], phase != "copy" {
            finish(ok: phase == "done", cancelled: phase == "cancel", message: s["message"] ?? "")
            return
        }
        if !alive {
            finish(ok: false, cancelled: false, message: "가져오기가 갑자기 멈췄어. 다시 실행해줘")
            return
        }
        if let s = state { showProgress(s) }
    }

    func showProgress(_ s: [String: String]) {
        let total = Double(s["total_bytes"] ?? "") ?? 0
        let doneBytes = Double(s["done_bytes"] ?? "") ?? 0
        let current = min(fileSize(s["part"] ?? ""), Double(s["size"] ?? "") ?? 0)
        shownBytes = max(shownBytes, min(doneBytes + current, total))

        let percent = total > 0 ? min(99, Int(shownBytes / total * 100)) : 0

        // 최근 30초 속도로 남은 시간 계산
        let now = ProcessInfo.processInfo.systemUptime
        samples.append((now, shownBytes))
        while samples.count > 2 && now - samples[0].time > 30 { samples.removeFirst() }
        var remain = ""
        if let first = samples.first, now - first.time >= 3, shownBytes > first.bytes {
            let speed = (shownBytes - first.bytes) / (now - first.time)
            remain = remainText((total - shownBytes) / speed)
        }

        if stopping {
            setTitle("💾 중단 중…")
        } else {
            setTitle(remain.isEmpty ? "💾 \(percent)%" : "💾 \(percent)% · \(remain)")
        }
        countItem.title = "\(s["done_files"] ?? "0") / \(s["total_files"] ?? "0")개 · \(gigabytes(shownBytes)) / \(gigabytes(total))"
        timeItem.title = remain.isEmpty ? "남은 시간 계산 중" : "약 \(remain) 남음"
        fileItem.title = "현재: \(s["name"] ?? "")"
    }

    // 결과는 클릭해서 확인할 때까지 상단바에 남겨둔다
    func finish(ok: Bool, cancelled: Bool, message: String) {
        finished = true
        timer?.invalidate()
        setTitle(ok ? "✅ 완료" : (cancelled ? "⏹ 중단됨" : "⚠️ 확인 필요"))
        countItem.title = message
        timeItem.isHidden = true
        fileItem.isHidden = true
        stopItem.title = "닫기"
        stopItem.isEnabled = true
        stopItem.action = #selector(AppDelegate.quit)
    }

    func menuWillOpen(_ menu: NSMenu) {
        if finished { resultSeen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        if resultSeen { quit() }
    }

    @objc func stopImport() {
        guard !finished, !stopping else { return }
        stopping = true
        stopItem.isEnabled = false
        stopItem.title = "중단하는 중…"
        setTitle("💾 중단 중…")
        kill(pid, SIGTERM)   // import-sd.sh가 복사 중이던 임시 파일을 지우고 멈춤
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }
}

guard CommandLine.arguments.count == 3, let pid = pid_t(CommandLine.arguments[2]), pid > 1 else {
    fputs("사용법: sdprogress <상태파일> <PID>\n", stderr)
    exit(1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // Dock에 아이콘을 띄우지 않음
let delegate = AppDelegate(statePath: CommandLine.arguments[1], pid: pid)
app.delegate = delegate
app.run()
