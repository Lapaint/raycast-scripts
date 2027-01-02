#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Import SD Card
# @raycast.mode compact
# @raycast.icon 💾
# @raycast.packageName Photo
# @raycast.argument1 { "type": "text", "placeholder": "비워두기 / 기록만 / 빠르게", "optional": true }

# SD카드의 사진·영상 중 "아직 안 가져온 것만" 외장하드로 복사한다. (SD카드 파일은 지우지 않음)
#   결과: LIBRARY/연도/연도-월-일/원본/RAW, JPG, HEIF, 영상 (있는 종류의 폴더만 생성)
#   연도·날짜 폴더는 각 파일의 촬영 시각으로 자동 결정되므로 해가 바뀌어도 수정할 필요 없음.
#
# 진행 순서
#   1) 카드 전체를 장부(.imported-log.txt)와 한 번에 대조해서 새 파일만 남긴다.
#   2) 외장하드 용량이 충분한지 확인한다.
#   3) 복사한다. 진행도는 상단바(sdprogress)에 표시하고, 끝나면 맥 알림을 보낸다.
#      복사 중에는 맥이 자동으로 잠자지 않게 하고, 중복 실행은 막는다.
#
# 입력칸
#   비워두기  : 평소 가져오기 (카드 전체 확인)
#   기록만    : 복사 없이 카드의 파일을 전부 "가져온 것"으로 표시
#   빠르게    : 카드별 마지막 촬영 시각 이후 파일만 확인 (카메라 시계가 틀리면 놓칠 수 있음)

# ===== 설정 (필요하면 여기만 바꾸기) =====
LIBRARY="/Volumes/SAMSUNG/01_사진"   # 2026, 2027 같은 연도 폴더가 들어있는 상위 폴더
CUTOFF_HOUR=0                        # 이 시각 이전에 찍은 사진은 전날 폴더로 (0이면 끔)
AUTO_EJECT=0                         # 1이면 가져온 뒤 SD카드를 자동으로 꺼냄
MARGIN_MIN=60                        # "빠르게"에서 기준 시각보다 몇 분 앞부터 볼지
MIN_FREE_MB=500                      # 복사 후에도 외장하드에 남겨둘 최소 여유 공간
PROGRESS_BIN="$HOME/.local/bin/sdprogress"   # 상단바 표시 프로그램 (없어도 복사는 됨)
# ========================================

ORIG_NAME="원본"
VIDEO_DIR="영상"
LOG="$LIBRARY/.imported-log.txt"     # 가져온 파일 장부: 이름|크기|촬영시각
MARKS="$LIBRARY/.import-marks.txt"   # 카드별 기준 시각: 카드ID|촬영시각

MODE="normal"
case "$1" in
  기록만|log)   MODE="baseline" ;;
  빠르게|quick) MODE="quick" ;;
esac

# macOS / 리눅스 양쪽에서 동작하도록 명령 분기
if [ "$(uname)" = "Darwin" ]; then
  STAT_FMT=(-f '%m|%z|%N')
  file_size() { stat -f %z "$1"; }
  fmt_date()  { date -r "$1" +"$2"; }
  card_id() {
    local id
    id=$(diskutil info "$1" 2>/dev/null | awk -F': *' '/Volume UUID/ {print $2; exit}')
    [ -z "$id" ] && id=$(diskutil info "$1" 2>/dev/null | awk -F': *' '/Partition UUID/ {print $2; exit}')
    [ -z "$id" ] && id="name:$(basename "$1")"
    echo "$id"
  }
else
  STAT_FMT=(-c '%Y|%s|%n')
  file_size() { stat -c %s "$1"; }
  fmt_date()  { date -d "@$1" +"$2"; }
  card_id()   { echo "name:$(basename "$1")"; }
fi

# 1) 외장하드 확인 (없으면 아무것도 만들지 않고 종료)
if [ ! -d "$LIBRARY" ]; then
  echo "외장하드가 연결 안 돼 있어 (${LIBRARY})"
  exit 1
fi
if ! touch "$LOG" "$MARKS" 2>/dev/null; then
  echo "외장하드에 쓸 수 없어 (${LIBRARY})"
  exit 1
fi

NOW=$(date +%s)
TMP="${TMPDIR:-/tmp}"; TMP="${TMP%/}"
TMP_REF="$TMP/import-sd-ref.$$"
TMP_LIST="$TMP/import-sd-list.$$"
STATE="$TMP/import-sd.state"         # 상단바 프로그램이 읽는 진행 상황
LOCK="$TMP/import-sd.lock"           # 중복 실행 방지

# 2) 이미 실행 중이면 진행도만 알려주고 종료 (비정상 종료로 남은 잠금은 무시)
running_pid() {
  local p
  p=$(cat "$LOCK/pid" 2>/dev/null)
  [ -n "$p" ] && ps -p "$p" -o command= 2>/dev/null | grep -q 'import-sd' && echo "$p"
}
if ! mkdir "$LOCK" 2>/dev/null; then
  [ -s "$LOCK/pid" ] || sleep 1      # 방금 시작한 쪽이 PID를 적을 시간
  if [ -n "$(running_pid)" ]; then
    pct=$(awk -F= '{v[$1] = $2} END {if (v["phase"] == "copy" && v["total_bytes"] > 0) printf " (%d%%)", v["done_bytes"] * 100 / v["total_bytes"]}' "$STATE" 2>/dev/null)
    echo "이미 가져오는 중이야${pct}. 끝날 때까지 기다려줘"
    exit 1
  fi
  rm -rf "$LOCK"
  if ! mkdir "$LOCK" 2>/dev/null; then echo "이미 가져오는 중이야. 끝날 때까지 기다려줘"; exit 1; fi
fi
echo "$$" > "$LOCK/pid"
rm -f "$STATE"
trap 'rm -rf "$TMP_REF" "$TMP_LIST" "$LOCK"' EXIT

# 중단 요청(상단바의 "중단")을 받으면 복사 중이던 cp를 멈춘다
cancelled=0
cp_pid=""
trap 'cancelled=1; [ -n "$cp_pid" ] && kill "$cp_pid" 2>/dev/null' TERM INT HUP

# 진행 상황 기록 (프로그램을 새로 띄우지 않는 bash 내장 명령만 사용)
total_bytes=0; total_files=0; done_bytes=0; done_files=0
write_state() {   # 단계 메시지 파일이름 임시파일 크기
  printf 'phase=%s\nmessage=%s\ntotal_bytes=%s\ndone_bytes=%s\ntotal_files=%s\ndone_files=%s\nname=%s\npart=%s\nsize=%s\nend=1\n' \
    "$1" "$2" "$total_bytes" "$done_bytes" "$total_files" "$done_files" "$3" "$4" "$5" > "$STATE"
}

notify() {   # 제목 내용 소리
  [ "$(uname)" = "Darwin" ] || return 0
  osascript -e 'on run argv' \
    -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name (item 3 of argv)' \
    -e 'end run' "$1" "$2" "$3" >/dev/null 2>&1
}

found_card=0
raw=0; jpg=0; heif=0; vid=0; done_cnt=0; fail=0; logged=0; quick=0
read_err=0; unknown=0; unknown_ext=""
cards=(); card_ids=(); card_marks=(); card_maxes=(); card_fails=(); card_results=()

# ========== 3) 카드를 읽고 새 파일 고르기 ==========

for vol in /Volumes/*; do
  [ -d "$vol/DCIM" ] || continue
  case "$LIBRARY" in "$vol"/*) continue ;; esac   # 사진 보관 드라이브는 제외
  found_card=1
  card_fail=0

  # 카드 안에서 사진/영상이 들어있는 위치 (소니 영상 폴더 포함, 미리보기 SUB·썸네일은 제외)
  dirs=()
  for d in "$vol/DCIM" "$vol/PRIVATE/M4ROOT/CLIP" "$vol/PRIVATE/AVCHD/BDMV/STREAM"; do
    [ -d "$d" ] && dirs+=("$d")
  done

  # ---- "빠르게"일 때만: 기준 시각 이후 파일만 후보로 ----
  cid=$(card_id "$vol")
  mark=$(awk -F'|' -v id="$cid" '$1 == id {m = $2} END {print m}' "$MARKS")
  newer=()
  if [ "$MODE" = "quick" ] && [ -n "$mark" ]; then
    ref=$((mark - MARGIN_MIN * 60))
    touch -t "$(fmt_date "$ref" "%Y%m%d%H%M.%S")" "$TMP_REF"
    newer=(-newer "$TMP_REF")
    quick=1
  fi

  # ---- 장부와 한 번에 대조 ----
  # find가 파일 정보를 한꺼번에 뽑고(stat을 파일마다 따로 실행하지 않음),
  # awk가 장부를 한 번만 읽어서 새 파일만 골라낸다.
  # 출력: 종류<TAB>촬영시각<TAB>크기<TAB>경로
  # 마지막 줄: #STAT<TAB>건너뜀<TAB>최신촬영시각<TAB>모르는형식수<TAB>새파일수<TAB>새파일용량<TAB>모르는확장자
  # 카드를 끝까지 읽지 못하면 "새 파일 없음"으로 착각하지 않도록 따로 표시한다.
  if ! find "${dirs[@]}" -type f ! -name '.*' "${newer[@]}" -exec stat "${STAT_FMT[@]}" {} + > "$TMP_LIST" 2>/dev/null; then
    read_err=1
    card_fail=1
  fi
  result=$(
    awk -F'|' -v now="$NOW" -v vdir="$VIDEO_DIR" -v logf="$LOG" '
      BEGIN {
        split("arw cr2 cr3 nef nrw raf dng orf rw2 pef srw", a, " "); for (i in a) kind[a[i]] = "RAW"
        split("jpg jpeg", a, " ");                                    for (i in a) kind[a[i]] = "JPG"
        split("heic heif hif", a, " ");                               for (i in a) kind[a[i]] = "HEIF"
        split("mp4 mov mts m2ts avi mxf 3gp", a, " ");                for (i in a) kind[a[i]] = vdir
        # 카메라가 만드는 관리용 파일은 모르는 형식으로 세지 않음
        split("thm lrv xml dat ctg bin bdm cpi mpl ind db ini txt xmp", a, " "); for (i in a) junk[a[i]] = 1
        skipped = 0; maxm = 0; unk = 0; exts = ""; newn = 0; newb = 0
      }
      FILENAME == logf { seen[$0] = 1; next }       # 장부 읽기
      {
        mtime = $1; size = $2
        path = substr($0, length($1) + length($2) + 3)
        n = split(path, parts, "/"); base = parts[n]
        e = base; sub(/^.*\./, "", e); e = tolower(e)
        if (!(e in kind)) {                          # 사진·영상이 아니면 가져오지 않되, 모르는 형식은 알림
          if (!(e in junk)) { unk++; if (!(e in seen_ext)) { seen_ext[e] = 1; exts = exts (exts == "" ? "" : ",") e } }
          next
        }
        if (mtime <= now + 86400 && mtime > maxm) maxm = mtime   # 미래 시각(시계 오류)은 기준에서 제외
        if ((base "|" size "|" mtime) in seen) { skipped++; next }
        newn++; newb += size
        printf "%s\t%s\t%s\t%s\n", kind[e], mtime, size, path
      }
      END { printf "#STAT\t%d\t%d\t%d\t%d\t%.0f\t%s\n", skipped, maxm, unk, newn, newb, exts }
    ' "$LOG" "$TMP_LIST"
  )

  stat_line=$(printf '%s\n' "$result" | tail -n 1)
  IFS=$'\t' read -r tag c_skip c_max c_unk c_new c_bytes c_exts <<< "$stat_line"
  if [ "$tag" != "#STAT" ]; then   # 대조가 중간에 실패한 경우
    read_err=1; card_fail=1; c_skip=0; c_max=0; c_unk=0; c_new=0; c_bytes=0; c_exts=""
  fi
  if [ "$c_unk" -gt 0 ]; then
    unknown=$((unknown + c_unk))
    unknown_ext="${unknown_ext:+${unknown_ext},}${c_exts}"
  fi
  done_cnt=$((done_cnt + c_skip))
  total_files=$((total_files + c_new))
  total_bytes=$((total_bytes + c_bytes))

  cards+=("$vol"); card_ids+=("$cid"); card_marks+=("$mark")
  card_maxes+=("$c_max"); card_fails+=("$card_fail"); card_results+=("$result")
done

# ========== 4) 복사 준비 ==========
copying=0
if [ "$MODE" != "baseline" ] && [ "$total_files" -gt 0 ] && [ "$cancelled" -eq 0 ]; then
  # 용량 확인
  free_mb=$(df -Pk "$LIBRARY" | awk 'NR == 2 {printf "%d", $4 / 1024}')
  need_mb=$((total_bytes / 1048576 + MIN_FREE_MB))
  if [ -n "$free_mb" ] && [ "$free_mb" -lt "$need_mb" ]; then
    lack=$(awk -v m=$((need_mb - free_mb)) 'BEGIN {printf "%.1f", m / 1024}')
    echo "외장하드 공간이 ${lack}GB 부족해. 복사를 시작하지 않았어 (새 파일 ${total_files}개)"
    exit 1
  fi

  copying=1
  write_state copy "" "" "" 0

  # 복사하는 동안 자동 잠자기 방지 (이 스크립트가 끝나면 같이 끝남)
  command -v caffeinate >/dev/null && { caffeinate -i -w $$ >/dev/null 2>&1 & disown $!; }

  # 상단바 표시 (이전 완료 표시가 남아 있으면 교체)
  if [ -x "$PROGRESS_BIN" ]; then
    pkill -x sdprogress 2>/dev/null
    "$PROGRESS_BIN" "$STATE" $$ >/dev/null 2>&1 &
    disown $!
  fi
fi

# ========== 5) 새 파일 처리 ==========
for ((i = 0; i < ${#cards[@]}; i++)); do
  vol="${cards[$i]}"; cid="${card_ids[$i]}"; mark="${card_marks[$i]}"
  c_max="${card_maxes[$i]}"; card_fail="${card_fails[$i]}"

  while IFS=$'\t' read -r kind mtime size f; do
    [ "$kind" = "#STAT" ] && continue
    [ -z "$f" ] && continue
    if [ "$cancelled" -eq 1 ]; then card_fail=1; break; fi
    base="${f##*/}"
    key="${base}|${size}|${mtime}"

    if [ "$MODE" = "baseline" ]; then
      echo "$key" >> "$LOG"
      logged=$((logged+1))
      continue
    fi

    adj=$((mtime - CUTOFF_HOUR * 3600))
    read -r year day <<< "$(fmt_date "$adj" "%Y %Y-%m-%d")"
    dest_dir="$LIBRARY/$year/$day/$ORIG_NAME/$kind"
    target="$dest_dir/$base"

    # 같은 이름의 파일이 이미 있을 때
    #   내용까지 같으면 가져온 것으로 간주하고, 다르면 _1, _2를 붙여 덮어쓰기 방지
    #   (크기만 비교하면 무압축 RAW처럼 크기가 똑같은 다른 사진을 놓칠 수 있음)
    same=0
    stem="${base%.*}"
    orig_ext="${base##*.}"
    n=1
    while [ -e "$target" ]; do
      if [ "$(file_size "$target")" = "$size" ] && cmp -s "$f" "$target"; then same=1; break; fi
      target="$dest_dir/${stem}_${n}.${orig_ext}"
      n=$((n+1))
    done
    if [ "$same" -eq 1 ]; then
      echo "$key" >> "$LOG"
      done_cnt=$((done_cnt+1))
      done_files=$((done_files+1)); done_bytes=$((done_bytes+size))
      continue
    fi

    # 임시 이름(.part)으로 복사 → 크기 확인 → 제 이름으로 변경
    mkdir -p "$dest_dir"
    write_state copy "" "$base" "$target.part" "$size"
    cp -p "$f" "$target.part" 2>/dev/null &
    cp_pid=$!
    wait "$cp_pid"; cp_ok=$?
    if [ "$cancelled" -eq 1 ]; then   # 중단: 반쯤 복사된 파일을 지우고 멈춤
      kill "$cp_pid" 2>/dev/null; wait "$cp_pid" 2>/dev/null
      cp_pid=""
      rm -f "$target.part"
      card_fail=1
      break
    fi
    cp_pid=""
    if [ "$cp_ok" -eq 0 ] && [ "$(file_size "$target.part")" = "$size" ]; then
      mv "$target.part" "$target"
      echo "$key" >> "$LOG"
      case "$kind" in
        RAW) raw=$((raw+1)) ;;
        JPG) jpg=$((jpg+1)) ;;
        HEIF) heif=$((heif+1)) ;;
        *)   vid=$((vid+1)) ;;
      esac
    else
      rm -f "$target.part"
      fail=$((fail+1))
      card_fail=1
    fi
    done_files=$((done_files+1)); done_bytes=$((done_bytes+size))
  done <<< "${card_results[$i]}"

  # ---- 기준 시각 갱신 (실패 없을 때만, 뒤로 가지 않게) ----
  if [ "$card_fail" -eq 0 ] && [ "${c_max:-0}" -gt 0 ]; then
    new_mark=$c_max
    if [ -n "$mark" ] && [ "$mark" -gt "$new_mark" ]; then new_mark=$mark; fi
    { awk -F'|' -v id="$cid" '$1 != id' "$MARKS"; echo "${cid}|${new_mark}"; } > "$MARKS.tmp" && mv "$MARKS.tmp" "$MARKS"
  fi

  # 문제없이 끝났고 설정이 켜져 있을 때만 SD카드 꺼내기
  if [ "$AUTO_EJECT" -eq 1 ] && [ "$card_fail" -eq 0 ] && [ "$MODE" != "baseline" ]; then
    diskutil eject "$vol" >/dev/null 2>&1
  fi
done

# 결과 알림 (변수 바로 뒤에 한글이 올 땐 반드시 ${ } 로 감싸기)
t="${SECONDS}초"
[ "$SECONDS" -ge 60 ] && t="$((SECONDS / 60))분 $((SECONDS % 60))초"
got="RAW ${raw} / JPG ${jpg}"
[ "$heif" -gt 0 ] && got="${got} / HEIF ${heif}"
got="${got} / 영상 ${vid}"
[ "$unknown" -gt 0 ] && t="${t} · ⚠️ 모르는 형식 ${unknown}개는 안 가져옴 (${unknown_ext})"
code=0
phase="done"
new_cnt=$((raw + jpg + heif + vid))
if [ "$found_card" -eq 0 ]; then
  msg="SD카드를 못 찾았어 (DCIM 폴더가 있는 드라이브가 없음)"; code=1
elif [ "$cancelled" -eq 1 ]; then
  msg="중단했어. ${got} 가져옴, 다시 실행하면 이어서 가져와 · ${t}"; code=1; phase="cancel"
elif [ "$read_err" -eq 1 ]; then
  msg="⚠️ 카드를 끝까지 못 읽었어. 포맷하지 말고 다시 실행해줘 (${got} 가져옴) · ${t}"; code=1; phase="fail"
elif [ "$MODE" = "baseline" ]; then
  msg="기록만: ${logged}개를 가져온 것으로 표시함 (이미 기록된 ${done_cnt}개) · ${t}"
elif [ "$fail" -gt 0 ]; then
  msg="${got} 가져옴, ${fail}개 실패. 다시 실행해줘 · ${t}"; code=1; phase="fail"
elif [ "$new_cnt" -eq 0 ]; then
  if [ "$quick" -eq 1 ]; then
    msg="새로 가져올 파일 없음 · ${t}"
  else
    msg="새로 가져올 파일 없음 (이미 ${done_cnt}개 가져옴) · ${t}"
  fi
else
  msg="${got} 가져옴 · ${t}"
fi

# 복사를 했을 때만 상단바와 맥 알림에도 결과를 남긴다
if [ "$copying" -eq 1 ]; then
  write_state "$phase" "$msg" "" "" 0
  case "$phase" in
    done)   notify "✅ SD카드 가져오기 완료" "$msg" "Glass" ;;
    cancel) ;;   # 직접 중단한 거라 알림은 생략
    *)      notify "⚠️ SD카드 가져오기 확인 필요" "$msg" "Basso" ;;
  esac
  [ -x "$PROGRESS_BIN" ] || msg="${msg} · 상단바 표시는 sdprogress 빌드 필요"
fi
echo "$msg"
exit $code
