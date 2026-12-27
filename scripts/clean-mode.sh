#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Clean Mode
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🧽
# @raycast.packageName Utilities
# @raycast.description 1분간 화면 검정 + 키보드 차단 (청소용)

BIN="$HOME/.local/bin/cleanmode"
LAST="/tmp/cleanmode.lastexit"

# 방금(2초 내) 단축키로 해제된 직후면 재실행하지 않음
if [ -f "$LAST" ] && [ $(( $(date +%s) - $(stat -f %m "$LAST") )) -lt 2 ]; then
  exit 0
fi

if pgrep -xq cleanmode; then
  pkill -x cleanmode
  echo "청소 모드 해제"
else
  "$BIN" >/dev/null 2>&1 &
  disown
fi
