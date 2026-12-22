#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: ./install_link.sh /path/to/GodotProject"
  exit 1
fi

PROJECT_DIR="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_ADDON="$SCRIPT_DIR/addons/walow_agent"
TARGET_ADDON="$PROJECT_DIR/addons/walow_agent"

mkdir -p "$PROJECT_DIR/addons"
rm -rf "$TARGET_ADDON"
ln -s "$SOURCE_ADDON" "$TARGET_ADDON"
echo "Linked WALOW Agent to $TARGET_ADDON"
