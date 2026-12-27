#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Import SD Card
# @raycast.mode compact
# @raycast.icon 💾
# @raycast.packageName Photo
# @raycast.argument1 { "type": "text", "placeholder": "비워두기 / 기록만 / 전체확인", "optional": true }

# SD카드의 사진·영상 중 "아직 안 가져온 것만" 외장하드로 복사한다. (SD카드 파일은 지우지 않음)
#   결과: LIBRARY/연도/연도-월-일/원본/RAW, JPG, HEIF, 영상 (있는 종류의 폴더만 생성)
#   연도·날짜 폴더는 각 파일의 촬영 시각으로 자동 결정되므로 해가 바뀌어도 수정할 필요 없음.
#
# 빠르게 거르는 2단계
#   1단계: 카드마다 "마지막으로 가져온 촬영 시각"을 기억해 두고, 그 이후 파일만 후보로 뽑는다.
#          (여유 시간 MARGIN_MIN 만큼 앞당겨서 뽑음. 처음 보는 카드면 전체가 후보)
#   2단계: 후보를 장부(.imported-log.txt)와 한 번에 대조해서 새 파일만 남긴다.
#
# 입력칸
#   비워두기  : 평소 가져오기
#   기록만    : 복사 없이 카드의 파일을 전부 "가져온 것"으로 표시
#   전체확인  : 1단계를 건너뛰고 카드 전체를 장부와 대조 (카메라 시계가 틀렸을 때 등)

# ===== 설정 (필요하면 여기만 바꾸기) =====
LIBRARY="/Volumes/SAMSUNG/01_사진"   # 2026, 2027 같은 연도 폴더가 들어있는 상위 폴더
CUTOFF_HOUR=0                        # 이 시각 이전에 찍은 사진은 전날 폴더로 (0이면 끔)
AUTO_EJECT=0                         # 1이면 가져온 뒤 SD카드를 자동으로 꺼냄
MARGIN_MIN=60                        # 1단계에서 기준 시각보다 몇 분 앞부터 후보로 볼지
# ========================================

ORIG_NAME="원본"
VIDEO_DIR="영상"
LOG="$LIBRARY/.imported-log.txt"     # 가져온 파일 장부: 이름|크기|촬영시각
MARKS="$LIBRARY/.import-marks.txt"   # 카드별 기준 시각: 카드ID|촬영시각

MODE="normal"
case "$1" in
  기록만|log)    MODE="baseline" ;;
  전체확인|full) MODE="full" ;;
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
TMP_REF="${TMPDIR:-/tmp}/import-sd-ref.$$"
TMP_LIST="${TMPDIR:-/tmp}/import-sd-list.$$"
trap 'rm -f "$TMP_REF" "$TMP_LIST"' EXIT

found_card=0
raw=0; jpg=0; heif=0; vid=0; done_cnt=0; fail=0; logged=0; quick=0
read_err=0; unknown=0; unknown_ext=""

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

  # ---- 1단계: 기준 시각 이후 파일만 후보로 ----
  cid=$(card_id "$vol")
  mark=$(awk -F'|' -v id="$cid" '$1 == id {m = $2} END {print m}' "$MARKS")
  newer=()
  if [ "$MODE" = "normal" ] && [ -n "$mark" ]; then
    ref=$((mark - MARGIN_MIN * 60))
    touch -t "$(fmt_date "$ref" "%Y%m%d%H%M.%S")" "$TMP_REF"
    newer=(-newer "$TMP_REF")
    quick=1
  fi

  # ---- 2단계: 후보를 장부와 한 번에 대조 ----
  # find가 파일 정보를 한꺼번에 뽑고(stat을 파일마다 따로 실행하지 않음),
  # awk가 장부를 한 번만 읽어서 새 파일만 골라낸다.
  # 출력: 종류<TAB>촬영시각<TAB>크기<TAB>경로
  # 마지막 줄: #STAT<TAB>건너뜀<TAB>최신촬영시각<TAB>모르는형식수<TAB>모르는확장자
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
        skipped = 0; maxm = 0; unk = 0; exts = ""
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
        printf "%s\t%s\t%s\t%s\n", kind[e], mtime, size, path
      }
      END { printf "#STAT\t%d\t%d\t%d\t%s\n", skipped, maxm, unk, exts }
    ' "$LOG" "$TMP_LIST"
  )

  stat_line=$(printf '%s\n' "$result" | tail -n 1)
  IFS=$'\t' read -r tag c_skip c_max c_unk c_exts <<< "$stat_line"
  if [ "$tag" != "#STAT" ]; then   # 대조가 중간에 실패한 경우
    read_err=1; card_fail=1; c_skip=0; c_max=0; c_unk=0; c_exts=""
  fi
  if [ "$c_unk" -gt 0 ]; then
    unknown=$((unknown + c_unk))
    unknown_ext="${unknown_ext:+${unknown_ext},}${c_exts}"
  fi
  done_cnt=$((done_cnt + c_skip))

  # ---- 새 파일만 처리 ----
  while IFS=$'\t' read -r kind mtime size f; do
    [ "$kind" = "#STAT" ] && continue
    [ -z "$f" ] && continue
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
      continue
    fi

    # 임시 이름(.part)으로 복사 → 크기 확인 → 제 이름으로 변경
    mkdir -p "$dest_dir"
    if cp -p "$f" "$target.part" && [ "$(file_size "$target.part")" = "$size" ]; then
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
  done <<< "$result"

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
got="RAW ${raw} / JPG ${jpg}"
[ "$heif" -gt 0 ] && got="${got} / HEIF ${heif}"
got="${got} / 영상 ${vid}"
[ "$unknown" -gt 0 ] && t="${t} · ⚠️ 모르는 형식 ${unknown}개는 안 가져옴 (${unknown_ext})"
if [ "$found_card" -eq 0 ]; then
  echo "SD카드를 못 찾았어 (DCIM 폴더가 있는 드라이브가 없음)"
  exit 1
elif [ "$read_err" -eq 1 ]; then
  echo "⚠️ 카드를 끝까지 못 읽었어. 포맷하지 말고 다시 실행해줘 (${got} 가져옴) · ${t}"
  exit 1
elif [ "$MODE" = "baseline" ]; then
  echo "기록만: ${logged}개를 가져온 것으로 표시함 (이미 기록된 ${done_cnt}개) · ${t}"
elif [ "$fail" -gt 0 ]; then
  echo "${got} 가져옴, ${fail}개 실패. 다시 실행해줘 · ${t}"
  exit 1
elif [ $((raw + jpg + heif + vid)) -eq 0 ]; then
  if [ "$quick" -eq 1 ]; then
    echo "새로 가져올 파일 없음 · ${t}"
  else
    echo "새로 가져올 파일 없음 (이미 ${done_cnt}개 가져옴) · ${t}"
  fi
else
  echo "${got} 가져옴 · ${t}"
fi
