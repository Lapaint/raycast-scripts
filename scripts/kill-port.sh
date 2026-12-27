#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Kill Port
# @raycast.mode compact

# Optional parameters:
# @raycast.icon 🔌
# @raycast.packageName Dev
# @raycast.argument1 { "type": "text", "placeholder": "포트 (비우면 8080 3000 5173)", "optional": true }
# @raycast.description 포트를 점유한 서버 프로세스 종료

# 입력 없으면 기본 포트, 쉼표/공백 둘 다 허용
PORTS="${1:-8080 3000 5173}"
PORTS="${PORTS//,/ }"

result=""
for p in $PORTS; do
  # LISTEN 중인 서버만 (브라우저 같은 접속 쪽은 건드리지 않음)
  pids=$(lsof -ti tcp:"$p" -sTCP:LISTEN 2>/dev/null | tr '\n' ' ')

  if [ -n "$pids" ]; then
    names=$(ps -o comm= -p "$(echo $pids | tr ' ' ',')" | xargs -n1 basename | sort -u | tr '\n' ' ')
    kill $pids 2>/dev/null
    sleep 0.5
    # 안 죽은 프로세스는 강제 종료
    for pid in $pids; do
      kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null
    done
    result+="✅ ${p}(${names% }) "
  else
    result+="➖ ${p} 비어있음 "
  fi
done

echo "$result"
