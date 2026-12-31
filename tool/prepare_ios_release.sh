#!/bin/sh
# Archive の前に1回だけ実行する。
#   1. dart-define の値を確かめる（値は表示しない）
#   2. Google ログイン用の URL スキーム（GoogleSignIn.generated.xcconfig）を作る
#   3. flutter build ios --config-only で Generated.xcconfig を作る
#      --dart-define-from-file は必須。外すと Generated.xcconfig から
#      SUPABASE が消え、Apple / Google ログインが壊れる。
# この後 Xcode で Product → Archive。
# config-only をこのスクリプトの外で単体実行しない。
#
# 手元: tool/dart_defines.local.json
# CI: DART_DEFINES_FILE（Xcode Cloud は ci_post_clone.sh が書く）
# ビルド番号: CALONAVI_BUILD_NUMBER または CI_BUILD_NUMBER があるときだけ上書きする。
# CALONAVI_TEST_PURCHASE は渡さない。

set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT_DIR"

LOCAL_DEFINES="${DART_DEFINES_FILE:-tool/dart_defines.local.json}"

if [ ! -f "$LOCAL_DEFINES" ]; then
  echo "error: $LOCAL_DEFINES がありません。dart_defines.local.json.example をコピーして値を入れてください。" >&2
  exit 1
fi

python3 - "$LOCAL_DEFINES" <<'PY'
import json, re, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit("error: dart-define のファイルが JSON として読めません")
pat = re.compile(r"^([0-9]+)-[0-9a-z]+\.apps\.googleusercontent\.com$")
bad = []
for key in ("SUPABASE_URL", "SUPABASE_ANON_KEY"):
    v = data.get(key)
    if not isinstance(v, str) or not v.strip() or "YOUR_" in v:
        bad.append(f"{key}: 空か見本のまま")
url = str(data.get("SUPABASE_URL", ""))
if url and not url.startswith("https://"):
    bad.append("SUPABASE_URL: https:// で始まっていない")
if url.rstrip("/").endswith("/rest/v1"):
    bad.append("SUPABASE_URL: 末尾の /rest/v1/ を消してください")
web = str(data.get("GOOGLE_WEB_CLIENT_ID", "")).strip()
ios = str(data.get("GOOGLE_IOS_CLIENT_ID", "")).strip()
mw, mi = pat.match(web), pat.match(ios)
if not mw:
    bad.append("GOOGLE_WEB_CLIENT_ID: Web クライアントの「クライアント ID」(数字-英数字.apps.googleusercontent.com) ではない")
if not mi:
    bad.append("GOOGLE_IOS_CLIENT_ID: iOS クライアントの「クライアント ID」(数字-英数字.apps.googleusercontent.com) ではない（バンドル ID や com.googleusercontent.apps.… は不可）")
if mw and mi and mw.group(1) != mi.group(1):
    bad.append("GOOGLE_IOS_CLIENT_ID と GOOGLE_WEB_CLIENT_ID が別の Google Cloud プロジェクト（先頭の数字が違う）。同じプロジェクトの iOS と Web を使ってください")
if mw and mi and web == ios:
    bad.append("GOOGLE_IOS_CLIENT_ID と GOOGLE_WEB_CLIENT_ID が同じ値")
if "CALONAVI_TEST_PURCHASE" in data:
    bad.append("CALONAVI_TEST_PURCHASE: Archive 用の定義には入れない")
if bad:
    print("error: dart-define を直してください:", file=sys.stderr)
    for b in bad:
        print("  - " + b, file=sys.stderr)
    sys.exit(1)
print("OK: dart-define")
PY

# configure_google_signin_ios.sh は環境変数か tool/dart_defines.local.json を読む。
# CI ファイルを使うときは、値を表示せずに環境変数へ渡す。
if [ "$LOCAL_DEFINES" != "tool/dart_defines.local.json" ]; then
  GOOGLE_IOS_CLIENT_ID="$(python3 - "$LOCAL_DEFINES" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding="utf-8")).get("GOOGLE_IOS_CLIENT_ID", ""))
PY
)"
  GOOGLE_WEB_CLIENT_ID="$(python3 - "$LOCAL_DEFINES" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding="utf-8")).get("GOOGLE_WEB_CLIENT_ID", ""))
PY
)"
  export GOOGLE_IOS_CLIENT_ID GOOGLE_WEB_CLIENT_ID
fi

sh tool/configure_google_signin_ios.sh

BUILD_NUMBER="${CALONAVI_BUILD_NUMBER:-${CI_BUILD_NUMBER:-}}"
BUILD_NAME="${CALONAVI_BUILD_NAME:-}"
if [ -z "$BUILD_NAME" ]; then
  BUILD_NAME="$(python3 - <<'PY'
from pathlib import Path
for line in Path("pubspec.yaml").read_text(encoding="utf-8").splitlines():
    if line.startswith("version:"):
        print(line.split(":", 1)[1].strip().split("+", 1)[0])
        break
PY
)"
fi

set -- flutter build ios --config-only --release \
  --dart-define-from-file="$LOCAL_DEFINES" \
  --dart-define=officialFoodsEnabled=true \
  --build-name="$BUILD_NAME"
if [ -n "$BUILD_NUMBER" ]; then
  set -- "$@" --build-number="$BUILD_NUMBER"
fi
"$@"

GEN="ios/Flutter/Generated.xcconfig"
echo "---- 確認 ----"
grep FLUTTER_BUILD_NAME "$GEN"
grep FLUTTER_BUILD_NUMBER "$GEN"
if grep -q '^DART_DEFINES=' "$GEN"; then echo "DART_DEFINES: OK"; else echo "error: DART_DEFINES がありません" >&2; exit 1; fi
if grep -q 'CALONAVI_TEST_PURCHASE' "$GEN"; then
  echo "error: CALONAVI_TEST_PURCHASE が Release の定義に入っています" >&2
  exit 1
fi
if grep -q '^GOOGLE_REVERSED_CLIENT_ID=com\.googleusercontent\.apps\.' ios/Flutter/GoogleSignIn.generated.xcconfig; then
  echo "Google URL スキーム: OK"
else
  echo "error: Google URL スキームが作られていません" >&2
  exit 1
fi

# ウィジェットのビルド番号を本体に合わせる。値は表示しない。
WIDGET_BUILD="$(grep '^FLUTTER_BUILD_NUMBER=' "$GEN" | cut -d= -f2)"
python3 - "$WIDGET_BUILD" <<'PY'
import pathlib, re, sys
build = sys.argv[1].strip()
if not build.isdigit():
    sys.exit("error: FLUTTER_BUILD_NUMBER が整数ではありません")
path = pathlib.Path("ios/Runner.xcodeproj/project.pbxproj")
text = path.read_text(encoding="utf-8")
pattern = re.compile(
    r'(INFOPLIST_FILE = LockScreenMealWidget/Info.plist;\n(?:.*\n){0,12}?CURRENT_PROJECT_VERSION = )[^;]+;'
)
# 上の正規表現は Info.plist の後ろに CURRENT_PROJECT_VERSION が来る前提ではない。
# ウィジェット設定は CURRENT_PROJECT_VERSION の直後に INFOPLIST_FILE がある。
pattern = re.compile(
    r'(CODE_SIGN_STYLE = Automatic;\n\t+DEVELOPMENT_TEAM = [^;]+;\n\t+CURRENT_PROJECT_VERSION = )[^;]+(;\n\t+GENERATE_INFOPLIST_FILE = NO;\n\t+INFOPLIST_FILE = LockScreenMealWidget/Info.plist;)'
)
new, n = pattern.subn(rf'\g<1>{build}\2', text)
if n != 3:
    sys.exit(f"error: ウィジェットのビルド番号を3箇所更新できませんでした ({n})")
path.write_text(new, encoding="utf-8")
print("ウィジェットのビルド番号: OK")
PY

echo "準備完了。open ios/Runner.xcworkspace → Any iOS Device → Product → Archive"
