#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root/app"

if [[ ! -f android/key.properties ]]; then
  echo "缺少 app/android/key.properties，先按 app/android/RELEASE.md 配置上传密钥。" >&2
  exit 1
fi

target="${1:-appbundle}"
case "$target" in
  appbundle|aab)
    flutter pub get
    flutter build appbundle --release
    ;;
  apk)
    flutter pub get
    flutter build apk --release
    ;;
  split-apk)
    flutter pub get
    flutter build apk --release --split-per-abi
    ;;
  *)
    echo "用法: $0 [appbundle|apk|split-apk]" >&2
    exit 2
    ;;
esac
