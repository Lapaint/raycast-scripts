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
elif [ ! -x "$BIN" ]; then
  echo "cleanmode가 없어. README의 설치 2번(빌드)을 먼저 해줘"
  exit 1
else
  "$BIN" >/dev/null 2>&1 &
  pid=$!
  # 권한이 없으면 바로 종료되므로 잠깐 뒤에 확인
  sleep 0.7
  if kill -0 "$pid" 2>/dev/null; then
    disown "$pid"
  elif ! wait "$pid"; then
    echo "실행 실패. 시스템 설정에서 손쉬운 사용 권한을 확인해줘"
    exit 1
  fi
fi
