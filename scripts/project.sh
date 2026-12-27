#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "${1:-local}" in
local)
  if [ -e App/Relay.plist ] || [ -e App/RelayCA.cer ];then
    echo "发现推送配置，请移出 App 目录或使用 push 模式" >&2
    exit 1
  fi
  xcodegen generate ;;
push)
  test -s App/Relay.plist && test -s App/RelayCA.cer || { echo "缺少推送配置" >&2; exit 1; }
  sed 's|INFOPLIST_FILE: App/Info.plist|INFOPLIST_FILE: "$(DERIVED_FILE_DIR)/RelayInfo.plist"|' project.yml > local-push.yml
  cat scripts/push.yml.in >>local-push.yml
  xcodegen generate --spec local-push.yml ;;
*) exit 2 ;;
esac
