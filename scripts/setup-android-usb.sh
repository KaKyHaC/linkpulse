#!/usr/bin/env bash
set -euo pipefail

echo "=================================================="
echo " Настройка Android USB-модема на macOS"
echo " Поддержка: Intel и Apple Silicon (M1–M4)"
echo " Без отключения SIP и без перезагрузки"
echo "=================================================="
echo ""

ARCH="$(uname -m)"
echo "Архитектура этого Mac: $ARCH"

if ! command -v brew >/dev/null 2>&1; then
  echo "Ошибка: Homebrew не найден. Сначала установи Homebrew с https://brew.sh"
  exit 1
fi

echo "==> Устанавливаю TetherKit (user-space RNDIS мост)..."
brew install XiaoMiku01/tap/tetherkit-cli

echo ""
echo "==> Готово! Как пользоваться дальше:"
echo "1. Подключи Android-смартфон кабелем к Mac."
echo "2. На смартфоне включи: Настройки → Точка доступа и модем → USB-модем."
echo "3. Запусти в терминале:"
echo "   sudo tetherkit-cli"
echo ""
echo "LinkPulse автоматически увидит новый интерфейс (feth0) и начнёт мониторить его без разрывов!"
