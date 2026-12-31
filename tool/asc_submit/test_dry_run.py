#!/usr/bin/env python3
"""dry-run がネットワークも秘密も使わないことを確かめる。"""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    script = ROOT / "tool" / "asc_submit" / "submit.py"
    result = subprocess.run(
        [sys.executable, str(script), "--build", "14"],
        cwd=ROOT,
        check=False,
        capture_output=True,
        text=True,
        env={"PATH": "/usr/bin:/bin"},
    )
    if result.returncode != 0:
        raise SystemExit(result.stderr or result.stdout)
    if "dry-run" not in result.stdout:
        raise SystemExit("dry-run の表示がありません")
    if "App Store Connect は変更しません" not in result.stdout:
        raise SystemExit("dry-run の終了文がありません")
    if "BEGIN PRIVATE KEY" in result.stdout or "BEGIN PRIVATE KEY" in result.stderr:
        raise SystemExit("秘密鍵が出力されています")
    print("dry-run: OK")


if __name__ == "__main__":
    main()
