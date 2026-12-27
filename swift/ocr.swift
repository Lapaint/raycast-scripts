// 이미지 → 텍스트 인식(한글+영어) → 클립보드 복사
// 빌드: swiftc -O ocr.swift -o ~/.local/bin/ocr
import AppKit
import Vision

guard let path = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("--") }) else {
    fputs("사용법: ocr <이미지경로> [--no-copy]\n", stderr)
    exit(1)
}

let url = URL(fileURLWithPath: path)
guard let image = NSImage(contentsOf: url),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("이미지 로드 실패\n", stderr)
    exit(1)
}

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = true
request.recognitionLanguages = ["ko-KR", "en-US"]

do {
    try VNImageRequestHandler(cgImage: cg).perform([request])
} catch {
    fputs("인식 실패: \(error)\n", stderr)
    exit(1)
}

let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let text = lines.joined(separator: "\n")

if text.isEmpty { exit(2) } // 텍스트 없음

// --no-copy 옵션이면 클립보드에 넣지 않음 (번역 스크립트용)
if !CommandLine.arguments.contains("--no-copy") {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
print(text)
