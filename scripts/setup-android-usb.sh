#!/usr/bin/env bash
set -euo pipefail

echo "=================================================="
echo " Настройка Android USB-модема на macOS (BetterTether)"
echo " Поддержка: Intel (x64) и Apple Silicon (M1–M4)"
echo " Без Xcode, без Homebrew, без отключения SIP"
echo "=================================================="
echo ""

ARCH="$(uname -m)"
echo "Архитектура этого Mac: $ARCH"

if [[ "$ARCH" == "arm64" ]]; then
  ASSET="bettertether-darwin-arm64.tar.gz"
elif [[ "$ARCH" == "x86_64" ]]; then
  ASSET="bettertether-darwin-x64.tar.gz"
else
  echo "Неподдерживаемая архитектура: $ARCH"
  exit 1
fi

URL="https://github.com/s4wbvnny/BetterTether/releases/download/v0.9.3/$ASSET"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Скачиваю готовый бинарник $ASSET..."
curl -fL "$URL" -o "$TMP_DIR/$ASSET"
tar -xzf "$TMP_DIR/$ASSET" -C "$TMP_DIR"

BIN_PATH="$(find "$TMP_DIR" -type f -perm +111 ! -name '*.tar.gz' | head -n 1)"
if [[ -z "$BIN_PATH" ]]; then
  echo "Ошибка: не найден бинарник в архиве."
  exit 1
fi

if [[ -d "/opt/homebrew/bin" && -w "/opt/homebrew/bin" ]]; then
  TARGET="/opt/homebrew/bin/bettertether"
  cp "$BIN_PATH" "$TARGET"
  chmod +x "$TARGET"
  xattr -cr "$TARGET" 2>/dev/null || true
else
  TARGET="/usr/local/bin/bettertether"
  sudo mkdir -p /usr/local/bin
  sudo cp "$BIN_PATH" "$TARGET"
  sudo chmod +x "$TARGET"
  sudo xattr -cr "$TARGET" 2>/dev/null || true
fi

echo ""
echo "==> Установлено в: $TARGET"
"$TARGET" -version || true
echo ""
echo "==> Как пользоваться дальше:"
echo "1. Подключи Android-смартфон кабелем к Mac."
echo "2. На смартфоне включи: Настройки → Точка доступа и модем → USB-модем."
echo "3. Запусти в терминале:"
echo "   sudo bettertether"
echo ""
echo "LinkPulse автоматически увидит новый канал и начнёт мониторить его без разрывов!"
