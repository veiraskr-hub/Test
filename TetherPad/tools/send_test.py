#!/usr/bin/env python3
"""카메라 대신 PC에서 TetherPad로 사진을 FTP 업로드해 보는 테스트 도구.

예)
  python3 send_test.py 192.168.8.120 ~/Pictures/sample/*.JPG
  python3 send_test.py 192.168.8.120 ~/Pictures/sample --cameras 2 --interval 0.5

--cameras 2 를 주면 cam1, cam2 두 대가 동시에 보내는 상황을 흉내 냅니다.
표준 라이브러리만 사용합니다.
"""

import argparse
import ftplib
import pathlib
import sys
import threading
import time

IMAGE_EXTS = {".jpg", ".jpeg", ".heic", ".heif", ".hif", ".arw", ".png"}


def collect(paths):
    files = []
    for raw in paths:
        p = pathlib.Path(raw).expanduser()
        if p.is_dir():
            files += sorted(f for f in p.iterdir() if f.suffix.lower() in IMAGE_EXTS)
        elif p.is_file():
            files.append(p)
    return files


def upload(host, port, user, files, interval, active):
    with ftplib.FTP() as ftp:
        ftp.connect(host, port, timeout=30)
        ftp.login(user, "test")
        ftp.set_pasv(not active)
        ftp.sendcmd("TYPE I")
        ftp.cwd("/DCIM")  # 카메라처럼 하위 폴더로 이동(앱은 무시함)
        for f in files:
            start = time.time()
            with f.open("rb") as fh:
                ftp.storbinary(f"STOR {f.name}", fh, blocksize=1 << 16)
            took = time.time() - start
            size = f.stat().st_size / 1_000_000
            print(f"[{user}] {f.name}  {size:.1f}MB  {took:.2f}s  ({size / max(took, 1e-6):.1f}MB/s)")
            time.sleep(interval)
        print(f"[{user}] SIZE {files[-1].name} -> {ftp.sendcmd('SIZE ' + files[-1].name)}")
        ftp.quit()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("host", help="TetherPad 화면 위쪽에 표시된 iPad 주소")
    ap.add_argument("paths", nargs="+", help="보낼 사진 파일 또는 폴더")
    ap.add_argument("--port", type=int, default=2121)
    ap.add_argument("--cameras", type=int, default=1, help="동시에 보내는 카메라 수(사용자 이름 cam1, cam2 …)")
    ap.add_argument("--interval", type=float, default=0.3, help="사진 사이 간격(초)")
    ap.add_argument("--active", action="store_true", help="패시브 대신 액티브(PORT) 모드로 테스트")
    args = ap.parse_args()

    files = collect(args.paths)
    if not files:
        sys.exit("보낼 사진이 없습니다.")

    threads = [
        threading.Thread(target=upload, args=(args.host, args.port, f"cam{i + 1}", files, args.interval, args.active))
        for i in range(args.cameras)
    ]
    for t in threads:
        t.start()
    for t in threads:
        t.join()


if __name__ == "__main__":
    main()
