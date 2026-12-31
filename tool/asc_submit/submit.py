#!/usr/bin/env python3
"""App Store Connect へ審査提出する。既定は dry-run。書き込みは --submit のときだけ。

秘密の値は表示しない。必要な環境変数:
  ASC_ISSUER_ID
  ASC_KEY_ID_ADMIN
  ASC_PRIVATE_KEY_ADMIN
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "com.narutoaii.ayg"
PRIVACY_URL = "https://ayg.life/calonavi/legal/privacy"
SUPPORT_URL = "https://ayg.life/calonavi/legal/support"
DEFAULT_VERSION = "1.0.1"
DEFAULT_NOTES = (
    "食事、運動、体重を記録し、1日の残りカロリーを表示します。"
    "ログインは Sign in with Apple と Google です。"
    "課金はアプリ内課金です。"
    "ヘルスケア連携は任意です。"
)


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw(der: bytes) -> bytes:
    if len(der) < 8 or der[0] != 0x30:
        raise ValueError("ECDSA signature is not DER")
    index = 2 if der[1] < 0x80 else 3
    if der[index] != 0x02:
        raise ValueError("ECDSA signature is missing R")
    r_len = der[index + 1]
    r = der[index + 2 : index + 2 + r_len]
    index = index + 2 + r_len
    if der[index] != 0x02:
        raise ValueError("ECDSA signature is missing S")
    s_len = der[index + 1]
    s = der[index + 2 : index + 2 + s_len]
    r = r.lstrip(b"\x00").rjust(32, b"\x00")
    s = s.lstrip(b"\x00").rjust(32, b"\x00")
    if len(r) != 32 or len(s) != 32:
        raise ValueError("ECDSA signature length is invalid")
    return r + s


def load_private_key() -> str:
    raw = os.environ.get("ASC_PRIVATE_KEY_ADMIN", "")
    if not raw.strip():
        raise SystemExit("error: ASC_PRIVATE_KEY_ADMIN がありません")
    return raw.replace("\\n", "\n")


def make_token() -> str:
    issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
    key_id = os.environ.get("ASC_KEY_ID_ADMIN", "").strip()
    if not issuer or not key_id:
        raise SystemExit("error: ASC_ISSUER_ID と ASC_KEY_ID_ADMIN が必要です")
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer,
        "iat": now,
        "exp": now + 15 * 60,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode())
    )
    key_path = Path("/tmp/asc_submit_key.p8")
    try:
        key_path.write_text(load_private_key(), encoding="utf-8")
        os.chmod(key_path, 0o600)
        import subprocess

        der = subprocess.check_output(
            ["openssl", "dgst", "-sha256", "-sign", str(key_path)],
            input=signing_input.encode("ascii"),
        )
    finally:
        if key_path.exists():
            key_path.unlink()
    signature = b64url(der_to_raw(der))
    return signing_input + "." + signature


class Client:
    def __init__(self, token: str) -> None:
        self.token = token

    def request(self, method: str, path: str, body: dict | None = None) -> dict:
        data = None if body is None else json.dumps(body).encode("utf-8")
        req = urllib.request.Request(
            API + path,
            data=data,
            method=method,
            headers={
                "Authorization": "Bearer " + self.token,
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=60) as response:
                raw = response.read()
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", "replace")
            raise SystemExit(f"error: {method} {path} -> {error.code}\n{detail}") from error
        if not raw:
            return {}
        return json.loads(raw.decode("utf-8"))


def planned_steps(args: argparse.Namespace) -> list[str]:
    return [
        f"アプリ {BUNDLE_ID} を探す",
        f"バージョン {args.version} が無ければ作る",
        f"日本語のリリースノートを入れる",
        f"サポート URL を {SUPPORT_URL} にする",
        f"プライバシー URL を {PRIVACY_URL} にする",
        "審査メモを入れる（挨拶と動画の文言は入れない）",
        f"ビルド {args.build} をバージョンへ付ける",
        "審査提出を作り、項目を足し、submitted を true にする",
    ]


def find_app(client: Client) -> str:
    query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID})
    payload = client.request("GET", "/v1/apps?" + query)
    rows = payload.get("data") or []
    if not rows:
        raise SystemExit(f"error: バンドル ID {BUNDLE_ID} のアプリがありません")
    return rows[0]["id"]


def find_or_create_version(client: Client, app_id: str, version: str, submit: bool) -> str:
    query = urllib.parse.urlencode(
        {"filter[platform]": "IOS", "filter[versionString]": version}
    )
    payload = client.request("GET", f"/v1/apps/{app_id}/appStoreVersions?{query}")
    rows = payload.get("data") or []
    if rows:
        return rows[0]["id"]
    if not submit:
        return "(dry-run: 未作成)"
    created = client.request(
        "POST",
        "/v1/appStoreVersions",
        {
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": version},
                "relationships": {
                    "app": {"data": {"type": "apps", "id": app_id}}
                },
            }
        },
    )
    return created["data"]["id"]


def japanese_localization(client: Client, version_id: str) -> str | None:
    if version_id.startswith("(dry-run"):
        return None
    payload = client.request(
        "GET", f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations"
    )
    for row in payload.get("data") or []:
        if row.get("attributes", {}).get("locale") == "ja":
            return row["id"]
    return None


def patch_version_localization(
    client: Client, localization_id: str, whats_new: str, submit: bool
) -> None:
    body = {
        "data": {
            "type": "appStoreVersionLocalizations",
            "id": localization_id,
            "attributes": {"whatsNew": whats_new, "supportUrl": SUPPORT_URL},
        }
    }
    if submit:
        client.request("PATCH", f"/v1/appStoreVersionLocalizations/{localization_id}", body)


def patch_privacy(client: Client, app_id: str, submit: bool) -> None:
    infos = client.request("GET", f"/v1/apps/{app_id}/appInfos")
    info_rows = infos.get("data") or []
    if not info_rows:
        raise SystemExit("error: appInfos がありません")
    info_id = info_rows[0]["id"]
    locs = client.request("GET", f"/v1/appInfos/{info_id}/appInfoLocalizations")
    target = None
    for row in locs.get("data") or []:
        if row.get("attributes", {}).get("locale") == "ja":
            target = row["id"]
            break
    if target is None:
        raise SystemExit("error: 日本語の appInfoLocalization がありません")
    body = {
        "data": {
            "type": "appInfoLocalizations",
            "id": target,
            "attributes": {"privacyPolicyUrl": PRIVACY_URL},
        }
    }
    if submit:
        client.request("PATCH", f"/v1/appInfoLocalizations/{target}", body)


def patch_review_notes(client: Client, version_id: str, notes: str, submit: bool) -> None:
    if version_id.startswith("(dry-run"):
        return
    detail = client.request(
        "GET", f"/v1/appStoreVersions/{version_id}/appStoreReviewDetail"
    )
    detail_id = (detail.get("data") or {}).get("id")
    if not detail_id:
        raise SystemExit("error: appStoreReviewDetail がありません")
    body = {
        "data": {
            "type": "appStoreReviewDetails",
            "id": detail_id,
            "attributes": {"notes": notes},
        }
    }
    if submit:
        client.request("PATCH", f"/v1/appStoreReviewDetails/{detail_id}", body)


def find_build(client: Client, app_id: str, version: str, build: str) -> str:
    query = urllib.parse.urlencode(
        {
            "filter[app]": app_id,
            "filter[version]": build,
            "filter[preReleaseVersion.version]": version,
        }
    )
    payload = client.request("GET", "/v1/builds?" + query)
    rows = payload.get("data") or []
    if not rows:
        raise SystemExit(f"error: バージョン {version} のビルド {build} がありません")
    return rows[0]["id"]


def attach_build(client: Client, version_id: str, build_id: str, submit: bool) -> None:
    if not submit or version_id.startswith("(dry-run"):
        return
    client.request(
        "PATCH",
        f"/v1/appStoreVersions/{version_id}/relationships/build",
        {"data": {"type": "builds", "id": build_id}},
    )


def submit_review(client: Client, app_id: str, version_id: str, submit: bool) -> None:
    if not submit:
        return
    created = client.request(
        "POST",
        "/v1/reviewSubmissions",
        {
            "data": {
                "type": "reviewSubmissions",
                "attributes": {"platform": "IOS"},
                "relationships": {
                    "app": {"data": {"type": "apps", "id": app_id}}
                },
            }
        },
    )
    submission_id = created["data"]["id"]
    client.request(
        "POST",
        "/v1/reviewSubmissionItems",
        {
            "data": {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {
                        "data": {"type": "reviewSubmissions", "id": submission_id}
                    },
                    "appStoreVersion": {
                        "data": {"type": "appStoreVersions", "id": version_id}
                    },
                },
            }
        },
    )
    client.request(
        "PATCH",
        f"/v1/reviewSubmissions/{submission_id}",
        {
            "data": {
                "type": "reviewSubmissions",
                "id": submission_id,
                "attributes": {"submitted": True},
            }
        },
    )


def read_whats_new(path: Path) -> str:
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        raise SystemExit("error: リリースノートが空です")
    return text


def main() -> None:
    parser = argparse.ArgumentParser(description="App Store Connect 審査提出（既定 dry-run）")
    parser.add_argument("--version", default=DEFAULT_VERSION)
    parser.add_argument("--build", required=True, help="付けるビルド番号")
    parser.add_argument(
        "--notes-file",
        default="docs/release/1.0.1-whats-new-ja.txt",
        help="日本語のリリースノート",
    )
    parser.add_argument("--review-notes", default=DEFAULT_NOTES)
    parser.add_argument(
        "--submit",
        action="store_true",
        help="実際に App Store Connect を更新して審査へ出す。付けないときは dry-run",
    )
    args = parser.parse_args()

    notes_path = Path(args.notes_file)
    whats_new = read_whats_new(notes_path) if notes_path.exists() else ""
    print("mode:", "submit" if args.submit else "dry-run")
    print("version:", args.version)
    print("build:", args.build)
    print("privacy:", PRIVACY_URL)
    print("support:", SUPPORT_URL)
    for step in planned_steps(args):
        print("-", step)
    if "動画" in args.review_notes or "よろしく" in args.review_notes:
        raise SystemExit("error: 審査メモに挨拶または動画の文言があります")
    if not args.submit:
        if whats_new:
            print("whatsNew characters:", len(whats_new))
        print("dry-run のため App Store Connect は変更しません")
        return

    client = Client(make_token())
    app_id = find_app(client)
    version_id = find_or_create_version(client, app_id, args.version, submit=True)
    localization_id = japanese_localization(client, version_id)
    if localization_id is None:
        raise SystemExit("error: 日本語のバージョン文言がありません")
    if not whats_new:
        raise SystemExit("error: リリースノートのファイルがありません")
    patch_version_localization(client, localization_id, whats_new, submit=True)
    patch_privacy(client, app_id, submit=True)
    patch_review_notes(client, version_id, args.review_notes, submit=True)
    build_id = find_build(client, app_id, args.version, args.build)
    attach_build(client, version_id, build_id, submit=True)
    submit_review(client, app_id, version_id, submit=True)
    print("審査提出を送りました")


if __name__ == "__main__":
    main()
