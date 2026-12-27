#!/usr/bin/python3

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Check Hangul Filename
# @raycast.mode fullOutput

# Optional parameters:
# @raycast.icon 🔍
# @raycast.packageName Utilities
# @raycast.description Finder에서 선택한 파일/폴더의 한글 자소 분리(NFD) 여부 검사

import os
import subprocess
import unicodedata

# Finder 선택 항목 경로 가져오기 (선택 없으면 현재 Finder 폴더)
APPLESCRIPT = '''
tell application "Finder"
  set sel to selection as alias list
  set out to ""
  repeat with i in sel
    set out to out & POSIX path of i & linefeed
  end repeat
  if (count of sel) is 0 then
    try
      set out to POSIX path of (target of front Finder window as alias)
    end try
  end if
  return out
end tell
'''

r = subprocess.run(["osascript", "-e", APPLESCRIPT], capture_output=True, text=True)
paths = [p.rstrip("/") for p in r.stdout.splitlines() if p.strip()]
if not paths:
    print("선택된 파일이 없음")
    raise SystemExit(0)


def nfc(s):
    return unicodedata.normalize("NFC", s)


def actual_name(directory, name):
    """디스크에 실제로 저장된 이름(NFD일 수 있음)을 찾아 반환"""
    try:
        for n in os.listdir(directory):
            if nfc(n) == nfc(name):
                return n
    except OSError:
        pass
    return name


total = 0
bad = []  # 분리형인 항목의 표시용 경로


def check(name, display_path):
    global total
    total += 1
    if nfc(name) != name:
        bad.append(nfc(display_path))


for p in paths:
    directory, name = os.path.split(p)
    real = actual_name(directory, name)
    full = os.path.join(directory, real)
    is_dir = os.path.isdir(full)

    check(real, real + ("/" if is_dir else ""))

    if is_dir:
        for root, dirs, files in os.walk(full):
            rel_root = os.path.relpath(root, directory)
            for n in sorted(dirs):
                check(n, os.path.join(rel_root, n) + "/")
            for n in sorted(files):
                if n != ".DS_Store" and not n.startswith("._"):
                    check(n, os.path.join(rel_root, n))

# 결과 출력
location = nfc(os.path.dirname(paths[0]))
print(f"📂 {location}")
print()
if not bad:
    print(f"✅ 전부 정상 ({total}개 검사)")
else:
    print(f"❌ 분리형 {len(bad)}개 / 전체 {total}개")
    print("→ Fix Hangul Filename으로 수정 필요")
    print()
    for b in bad:
        print(f"  ❌ {b}")
