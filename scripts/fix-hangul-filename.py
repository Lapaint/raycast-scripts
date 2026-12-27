#!/usr/bin/python3

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Fix Hangul Filename
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🔤
# @raycast.packageName Utilities
# @raycast.description Finder에서 선택한 파일/폴더의 한글 자소 분리(NFD)를 완성형(NFC)으로 수정

import os
import subprocess
import unicodedata
import uuid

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


fixed = 0
failed = 0


def fix(path):
    """이름이 NFD면 NFC로 변경. 같은 이름으로 취급되는 문제를 피하려고 임시 이름을 거쳐서 변경"""
    global fixed, failed
    directory, name = os.path.split(path)
    # macOS가 외장 드라이브에 만드는 숨김 파일은 본 파일을 따라 움직이므로 건드리지 않음
    if name.startswith("._") or name == ".DS_Store":
        return
    target = nfc(name)
    if target == name:
        return
    tmp = os.path.join(directory, f".nfc-tmp-{uuid.uuid4().hex}")
    try:
        os.rename(path, tmp)
        # 비켜둔 뒤에도 같은 이름이 있으면 다른 파일이므로 덮어쓰지 않음
        if os.path.lexists(os.path.join(directory, target)):
            raise FileExistsError(target)
        os.rename(tmp, os.path.join(directory, target))
        fixed += 1
    except OSError:
        failed += 1
        if os.path.exists(tmp):
            os.rename(tmp, path)  # 실패 시 원래대로 복구


for p in paths:
    directory, name = os.path.split(p)
    p = os.path.join(directory, actual_name(directory, name))

    # 폴더면 안쪽부터 (깊은 곳 → 바깥 순서로 바꿔야 경로가 안 꼬임)
    if os.path.isdir(p):
        for root, dirs, files in os.walk(p, topdown=False):
            for n in files + dirs:
                fix(os.path.join(root, n))
    fix(p)

if fixed == 0 and failed == 0:
    print("✅ 수정할 파일 없음 (이미 정상)")
elif failed == 0:
    print(f"✅ {fixed}개 수정됨")
else:
    print(f"⚠️ {fixed}개 수정, {failed}개 실패")
