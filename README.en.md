# raycast-scripts

[한국어](README.md) | English

A collection of [Raycast Script Commands](https://manual.raycast.com/script-commands) I made to fix small, repetitive annoyances on my Mac.
Built together with Claude, then improved by using them myself and fixing the problems I found.

`macOS` · `Bash` · `Python` · `Swift` · `AppleScript`

> The scripts show their messages in Korean. See [Korean messages and settings](#korean-messages-and-settings) for translations.

## Tools

| Tool | The annoyance | What it does |
|---|---|---|
| Import SD Card | Moving and sorting photos from an SD card by hand | Copies only new photos and videos to an external drive, sorted by date |
| Clean Mode | Pressing keys by accident while cleaning the keyboard and screen | Shows a black screen with a 60-second timer and blocks keyboard input |
| Screen OCR | Text inside images and videos can't be selected and copied | Copies text (Korean and English) from a selected screen area to the clipboard |
| Screen Translate | Translating text inside images takes too many steps | Translates a selected screen area and shows the result in a dialog (other languages → Korean, Korean → English) |
| Fix Hangul Filename | Korean filenames created on macOS appear as separated letters on Windows | Renames files to the composed form (NFC) |
| Check Hangul Filename | It's hard to tell which filenames are affected | Lists filenames that are in the decomposed form |
| Kill Port | A dev server won't restart because its port is still in use | Stops the server process on that port (default: 8080, 3000, 5173) |

## What I improved along the way

- **Import SD Card**: The first version took about a minute to run. It now remembers the latest capture time for each card, checks only files newer than that, and compares them against the import log in a single pass. It never deletes or changes files on the SD card.
- **Import SD Card (safety)**: When a card couldn't be read completely, it used to report "no new files". It now shows a warning. Files with the same name and size but different content are both kept, HEIC and HIF are supported, and unknown file types are counted and reported.
- **Kill Port**: Waits up to 5 seconds for a normal shutdown before forcing it. It never force-kills processes on default database ports, and it leaves ports opened by Docker alone.
- **Fix Hangul Filename**: Skips hidden `._` files on external drives and never overwrites a different file that has the same name.
- **Clean Mode**: Can also be ended with the power button. I checked the actual system event values on my MacBook to support this.

## Installation

1. Download this repository.
2. Build the Swift tools. (Requires Xcode Command Line Tools)

   ```bash
   mkdir -p ~/.local/bin
   swiftc -O swift/cleanmode.swift -o ~/.local/bin/cleanmode
   swiftc -O swift/ocr.swift -o ~/.local/bin/ocr
   ```

3. In Raycast settings, add the `scripts` folder as a Script Directory.
4. Allow the permissions requested on first run.

| Tool | Required permission or setting |
|---|---|
| Clean Mode | Accessibility |
| Screen OCR, Screen Translate | Screen Recording |
| Fix / Check Hangul Filename | Permission to control Finder |
| Import SD Card | Change `LIBRARY` in `import-sd.sh` to a folder on your own external drive |

## Suggested hotkeys and aliases

These are only **suggestions**, based on what works well for me. Feel free to use whatever suits you.

| Tool | Hotkey | Alias |
|---|---|---|
| Clean Mode | `⌃⌥⌘C` | clean |
| Screen OCR | `⌃⌥⌘O` | - |
| Screen Translate | `⌃⌥⌘T` | tr |
| Fix Hangul Filename | `⌃⌥⌘H` | hangul |
| Check Hangul Filename | `⌃⌥⌘J` | - |
| Import SD Card | - | sd |
| Kill Port | - | port |

Set them under Script Commands in Raycast settings.

## Korean messages and settings

**Import SD Card input**

| Input | Meaning |
|---|---|
| (empty) | Import new files |
| `full` (or `전체확인`) | Check the whole card against the import log |
| `log` (or `기록만`) | Mark everything on the card as imported without copying |

**Common messages**

| Message | Meaning |
|---|---|
| 새로 가져올 파일 없음 | No new files to import |
| 카드를 끝까지 못 읽었어. 포맷하지 말고 다시 실행해줘 | The card couldn't be read completely. Don't format it; run the script again |
| SD카드를 못 찾았어 | No SD card found |
| 외장하드가 연결 안 돼 있어 | The external drive isn't connected |
| 비어있음 | Nothing is using this port |
| 강제 종료 | Force-killed |
| 인식된 텍스트 없음 | No text recognized |

**Screen Translate buttons:** 닫기 = Close, 원문 복사 = Copy original, 번역문 복사 = Copy translation

**Values you may want to change**

| File | Value | Meaning |
|---|---|---|
| `import-sd.sh` | `ORIG_NAME`, `VIDEO_DIR` | Folder names: `원본` (originals) and `영상` (videos) |
| `screen-translate.sh` | `translate ko` | Target language |
| `ocr.swift` | `recognitionLanguages` | OCR languages (rebuild after changing) |

## Notes

- **Screen Translate** sends the recognized text to an unofficial Google Translate endpoint. Don't use it with sensitive content.
- **Kill Port** stops processes without asking for confirmation.
- **Fix Hangul Filename** works on the **entire folder** in the front Finder window, including subfolders, when nothing is selected.
- **Import SD Card** can miss new photos if the camera's clock is behind. Before formatting a card, run it with `full` and check the number of photos yourself.
- **Clean Mode** ends after 60 seconds, or when you press `⌃⌥⌘C` or the power button.
