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

WAIT_SEC=5                                    # 정상 종료를 기다리는 시간(초)
DB_PORTS=" 1433 1521 3306 5432 6379 27017 "   # 데이터 손상을 막으려고 강제 종료하지 않는 포트

result=""
for p in $PORTS; do
  if ! [[ "$p" =~ ^[0-9]{1,5}$ ]]; then
    result+="⚠️ ${p} 포트 번호 아님 "
    continue
  fi

  # LISTEN 중인 서버만 (브라우저 같은 접속 쪽은 건드리지 않음)
  pids=$(lsof -ti tcp:"$p" -sTCP:LISTEN 2>/dev/null | tr '\n' ' ')

  if [ -n "$pids" ]; then
    names=$(ps -o comm= -p "$(echo $pids | tr ' ' ',')" | sed 's#.*/##' | sort -u | tr '\n' ' ')

    # Docker가 연 포트면 Docker 전체가 꺼지므로 건드리지 않음
    if [[ "$names" == *docker* ]]; then
      result+="⚠️ ${p} Docker 사용 중 (컨테이너를 직접 중지) "
      continue
    fi

    kill $pids 2>/dev/null
    # 스스로 정리하고 끝날 때까지 대기
    for ((i = 0; i < WAIT_SEC * 5; i++)); do
      kill -0 $pids 2>/dev/null || break
      sleep 0.2
    done

    alive=""
    for pid in $pids; do
      kill -0 "$pid" 2>/dev/null && alive+="$pid "
    done

    if [ -z "$alive" ]; then
      result+="✅ ${p}(${names% }) "
    elif [[ "$DB_PORTS" == *" $p "* ]]; then
      result+="⏳ ${p}(${names% }) 아직 종료 중 "
    elif kill -9 $alive 2>/dev/null; then
      result+="✅ ${p}(${names% }) 강제 종료 "
    else
      result+="❌ ${p}(${names% }) 종료 실패 "
    fi
  else
    result+="➖ ${p} 비어있음 "
  fi
done

echo "$result"
