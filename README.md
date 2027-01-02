# raycast-scripts

한국어 | [English](README.en.md)

맥을 쓰면서 반복되거나 불편했던 일을 [Raycast Script Commands](https://manual.raycast.com/script-commands)로 만든 도구 모음입니다.
Claude와 함께 만들고, 직접 사용하면서 문제를 찾아 고쳤습니다.

`macOS` · `Bash` · `Python` · `Swift` · `AppleScript`

## 도구

| 도구 | 불편했던 것 | 만든 것 |
|---|---|---|
| Import SD Card | SD카드 사진을 손으로 옮기고 분류하기 번거로움 | 새 사진·영상만 외장하드에 날짜별로 복사하고, 진행도와 남은 시간을 상단바에 표시 |
| Clean Mode | 노트북 키보드·스크린을 청소할 때 키가 잘못 눌림 | 검은 화면에 60초 타이머를 띄우고 키보드 입력 차단 |
| Screen OCR | 이미지·영상 속 글자는 드래그로 선택해 복사할 수 없음 | 드래그한 영역의 글자(한글·영어)를 클립보드에 복사 |
| Screen Translate | 이미지 속 외국어를 번역하기 번거로움 | 드래그한 영역을 번역해 창으로 표시 (외국어→한국어, 한국어→영어) |
| Fix Hangul Filename | 맥에서 만든 한글 파일명이 윈도우에서 자소 분리됨 | 파일명을 완성형(NFC)으로 변경 |
| Check Hangul Filename | 분리된 파일이 있는지 알기 어려움 | 분리형 파일명 검사 |
| Kill Port | 서버를 다시 켤 때 포트가 이미 사용 중이라 실행 실패 | 해당 포트의 서버 프로세스 종료 (기본 8080, 3000, 5173) |

## 만들면서 고친 것

- **Import SD Card**: 처음에는 실행에 약 1분이 걸렸습니다. 파일마다 기록을 따로 찾던 방식을, 카드 전체를 기록과 한 번에 대조하도록 바꿔 빨라졌습니다. SD카드의 파일은 지우거나 수정하지 않습니다.
- **Import SD Card (안전성)**: 카드를 끝까지 읽지 못했을 때 "새 파일 없음"으로 보이던 문제를 고쳐 경고를 띄웁니다. 이름과 크기가 같아도 내용이 다르면 둘 다 보관하고, HEIC·HIF를 지원하며, 모르는 형식은 개수를 알려줍니다. 카메라 시계가 늦어도 새 사진을 놓치지 않도록 카드 전체 확인을 기본으로 바꿨습니다.
- **Import SD Card (진행 상황)**: 복사 중에 Raycast 창을 벗어나면 얼마나 진행됐는지 알 수 없었습니다. 상단바에 용량 기준 진행도와 남은 시간을 표시하고, 끝나면 알림을 보냅니다. 상단바에서 중단할 수 있고, 다시 실행하면 이어서 가져옵니다.
- **Import SD Card (복사 중 사고 방지)**: 중복 실행과 복사 중 자동 잠자기를 막고, 외장하드 공간이 부족하면 복사를 시작하지 않습니다.
- **Kill Port**: 바로 강제 종료하지 않고 최대 5초 동안 정상 종료를 기다립니다. DB 기본 포트는 강제 종료하지 않고, Docker가 연 포트는 건드리지 않습니다.
- **Fix Hangul Filename**: 외장 드라이브의 `._` 숨김 파일은 건너뛰고, 같은 이름의 다른 파일이 있으면 덮어쓰지 않습니다.
- **Clean Mode**: 전원 버튼으로도 해제되도록, 실제 맥북에서 들어오는 시스템 이벤트 값을 확인해 반영했습니다.

## 설치

1. 저장소를 내려받습니다.
2. Swift 도구를 빌드합니다. (Xcode Command Line Tools 필요)

   ```bash
   mkdir -p ~/.local/bin
   swiftc -O swift/cleanmode.swift -o ~/.local/bin/cleanmode
   swiftc -O swift/ocr.swift -o ~/.local/bin/ocr
   swiftc -O swift/sdprogress.swift -o ~/.local/bin/sdprogress
   ```

3. Raycast 설정에서 `scripts` 폴더를 Script Directory로 추가합니다.
4. 처음 실행할 때 요청되는 권한을 허용합니다.

| 도구 | 필요한 권한·설정 |
|---|---|
| Clean Mode | 손쉬운 사용 |
| Screen OCR, Screen Translate | 화면 기록 |
| Fix / Check Hangul Filename | Finder 제어 |
| Import SD Card | `import-sd.sh`의 `LIBRARY`를 본인 외장하드 경로로 수정. 완료 알림이 안 뜨면 시스템 설정의 알림에서 스크립트 편집기 허용 |

## 추천 단축키·별칭

제가 쓰면서 편했던 구성을 바탕으로 한 **추천값**입니다. 꼭 따를 필요는 없으니 본인에게 편한 키로 바꿔 쓰세요.

| 도구 | 단축키 | 별칭 |
|---|---|---|
| Clean Mode | `⌃⌥⌘C` | 청소 |
| Screen OCR | `⌃⌥⌘O` | - |
| Screen Translate | `⌃⌥⌘T` | 번역 |
| Fix Hangul Filename | `⌃⌥⌘H` | 한글 |
| Check Hangul Filename | `⌃⌥⌘J` | - |
| Import SD Card | - | sd |
| Kill Port | - | 포트 |

Raycast 설정의 Script Commands에서 지정합니다.

## 주의

- **Screen Translate**는 인식한 글자를 구글의 비공식 번역 주소로 보냅니다. 민감한 내용에는 사용하지 마세요.
- **Kill Port**는 확인 창 없이 프로세스를 종료합니다.
- **Fix Hangul Filename**은 선택한 항목이 없으면 맨 앞 Finder 창의 **폴더 전체**(하위 폴더 포함)를 수정합니다.
- **Import SD Card**의 입력칸에 `빠르게`를 넣으면 마지막 촬영 시각 이후 파일만 확인하므로, 카메라 시계가 늦으면 새 사진을 놓칠 수 있습니다. SD카드를 포맷하기 전에는 입력칸을 비우고 실행한 뒤 사진 개수를 확인하세요.
- **Import SD Card**는 맥북 덮개를 닫으면 복사가 멈출 수 있습니다. 완료 후에는 Finder에서 꺼내기를 한 뒤 드라이브를 분리하세요.
- **Clean Mode**는 60초가 지나거나 `⌃⌥⌘C`, 전원 버튼을 누르면 해제됩니다.
