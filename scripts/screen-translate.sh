#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Screen Translate
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🌐
# @raycast.packageName Utilities
# @raycast.description 화면 영역을 드래그해서 번역 (외국어→한국어, 한국어→영어)

export LANG=en_US.UTF-8
export PYTHONIOENCODING=utf-8

OCR="$HOME/.local/bin/ocr"
IMG="/tmp/raycast-translate.png"

# 1. 영역 캡처
rm -f "$IMG"
screencapture -i -x "$IMG"
[ -f "$IMG" ] || exit 0

# 2. OCR (클립보드에 넣지 않음)
text=$("$OCR" "$IMG" --no-copy)
code=$?
rm -f "$IMG"
[ $code -eq 2 ] && { echo "인식된 텍스트 없음"; exit 0; }
[ $code -ne 0 ] && { echo "OCR 실패"; exit 1; }

# 3. 번역 (구글 비공식 무료 주소)
#    결과: 첫 줄 = 감지된 언어, 나머지 = 번역문
translate() {
  curl -s --max-time 10 -X POST \
    "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$1&dt=t" \
    --data-urlencode "q=$text" |
  /usr/bin/python3 -c '
import sys, json
d = json.load(sys.stdin)
print(d[2])
print("".join(s[0] for s in d[0] if s[0]))
' 2>/dev/null
}

parsed=$(translate ko)
if [ -z "$parsed" ]; then
  lang="?"
  result="(번역 실패 - 네트워크 확인)"
else
  lang=$(head -n1 <<< "$parsed")
  result=$(tail -n +2 <<< "$parsed")
  # 원문이 한국어면 영어로 다시 번역
  if [ "$lang" = "ko" ]; then
    parsed=$(translate en)
    result=$(tail -n +2 <<< "$parsed")
  fi
fi

# 4. 결과 창 (버튼을 눌렀을 때만 복사)
msg="[원문 · $lang]
$text

[번역]
$result"

choice=$(osascript - "$msg" <<'EOF'
on run argv
  activate
  try
    set r to display dialog (item 1 of argv) with title "Screen Translate" ¬
      buttons {"닫기", "원문 복사", "번역문 복사"} ¬
      default button "번역문 복사" cancel button "닫기"
    return button returned of r
  on error
    return "닫기"
  end try
end run
EOF
)

case "$choice" in
  "번역문 복사") printf '%s' "$result" | pbcopy; echo "📋 번역문 복사됨" ;;
  "원문 복사")   printf '%s' "$text"   | pbcopy; echo "📋 원문 복사됨" ;;
esac
