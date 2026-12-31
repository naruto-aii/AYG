#!/bin/sh
# Xcode Cloud がリポジトリを clone した直後に実行する。
# Flutter を入れ、dart-define を環境変数から書き、Archive 前の準備をする。
# 秘密の値は表示しない。CALONAVI_TEST_PURCHASE は渡さない。

set -eu

# このスクリプトの作業ディレクトリは ci_scripts。リポジトリ本体へ移る。
ROOT_DIR="${CI_PRIMARY_REPOSITORY_PATH:-}"
if [ -z "$ROOT_DIR" ]; then
  ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
fi
cd "$ROOT_DIR"

FLUTTER_VERSION="${CALONAVI_FLUTTER_VERSION:-3.50.4}"
FLUTTER_HOME="${CALONAVI_FLUTTER_HOME:-$HOME/flutter}"

if [ ! -x "$FLUTTER_HOME/bin/flutter" ]; then
  echo "Flutter $FLUTTER_VERSION を入れます"
  rm -rf "$FLUTTER_HOME"
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$FLUTTER_HOME"
fi
export PATH="$FLUTTER_HOME/bin:$PATH"

flutter --version
flutter precache --ios
flutter pub get

python3 - <<'PY'
import json, os, sys
required = [
    "SUPABASE_URL",
    "SUPABASE_ANON_KEY",
    "GOOGLE_WEB_CLIENT_ID",
    "GOOGLE_IOS_CLIENT_ID",
]
missing = [key for key in required if not os.environ.get(key, "").strip()]
if missing:
    print("error: 次の環境変数がありません: " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)
payload = {key: os.environ[key].strip() for key in required}
optional = [
    "OFF_CONTACT_EMAIL",
    "TERMS_URL",
    "PRIVACY_URL",
    "SUPPORT_URL",
    "ACCOUNT_DELETION_URL",
    "TOKUSHOHO_URL",
]
for key in optional:
    value = os.environ.get(key, "").strip()
    if value:
        payload[key] = value
payload["officialFoodsEnabled"] = True
path = "tool/dart_defines.ci.json"
with open(path, "w", encoding="utf-8") as handle:
    json.dump(payload, handle)
os.chmod(path, 0o600)
print("dart-define を書きました（値は出しません）")
PY

export DART_DEFINES_FILE="tool/dart_defines.ci.json"
if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  export CALONAVI_BUILD_NUMBER="$CI_BUILD_NUMBER"
fi

sh tool/prepare_ios_release.sh

# CocoaPods。flutter build ios --config-only のあとに揃える。
cd ios
pod install
echo "ci_post_clone: OK"
