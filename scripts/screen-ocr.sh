#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Screen OCR
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🔤
# @raycast.packageName Utilities
# @raycast.description 화면 영역을 드래그해서 텍스트를 클립보드로 복사 (한글+영어)

BIN="$HOME/.local/bin/ocr"
IMG="/tmp/raycast-ocr.png"

rm -f "$IMG"
screencapture -i -x "$IMG"   # 영역 드래그 (ESC = 취소)
[ -f "$IMG" ] || exit 0

text=$("$BIN" "$IMG")
code=$?
rm -f "$IMG"

if [ $code -eq 2 ]; then
  echo "인식된 텍스트 없음"
elif [ $code -ne 0 ]; then
  echo "OCR 실패"
else
  lines=$(printf "%s\n" "$text" | wc -l | tr -d ' ')
  echo "📋 ${lines}줄 복사됨"
fi
