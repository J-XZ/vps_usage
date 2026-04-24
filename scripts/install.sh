#!/usr/bin/env bash
set -euo pipefail

APP_BUNDLE_NAME="VPSUsage.app"
TARGET_DIR="/Applications"
FORCE=0
SKIP_BUILD=0

usage() {
  echo "用法: scripts/install.sh [--force] [--skip-build]"
  echo "  --force      覆盖已安装版本"
  echo "  --skip-build 跳过构建，直接安装已存在产物"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force) FORCE=1; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1"; usage; exit 1 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ "$SKIP_BUILD" -ne 1 ]]; then
  echo "==> 构建 Release 版本"
  swift build -c release
fi

BIN_PATH="$(find "${REPO_ROOT}/.build" -type f -path '*/release/VPSUsage' -print -quit)"
if [[ -z "${BIN_PATH}" || ! -f "${BIN_PATH}" ]]; then
  echo "未找到 Release 可执行文件: .build/**/release/VPSUsage"
  echo "请先执行: swift build -c release"
  exit 1
fi

BUNDLE_PATH="$(find "${REPO_ROOT}/.build" -type d -path '*/release/vps-usage_VPSUsage.bundle' -print -quit)"

STAGING_APP="${REPO_ROOT}/.build/install_staging/${APP_BUNDLE_NAME}"
echo "==> 组装应用包: ${STAGING_APP}"
rm -rf "$STAGING_APP"
mkdir -p "${STAGING_APP}/Contents/MacOS"
mkdir -p "${STAGING_APP}/Contents/Resources"

cp "${BIN_PATH}" "${STAGING_APP}/Contents/MacOS/VPSUsage"
chmod +x "${STAGING_APP}/Contents/MacOS/VPSUsage"

if [[ -n "${BUNDLE_PATH}" && -d "${BUNDLE_PATH}" ]]; then
  ditto "${BUNDLE_PATH}" "${STAGING_APP}/Contents/MacOS/$(basename "${BUNDLE_PATH}")"
fi

render_symbol_png() {
  local out_path="$1"
  local px="$2"
  local symbol="$3"
  swift - "$out_path" "$px" "$symbol" <<'SWIFT'
import AppKit

let out = CommandLine.arguments[1]
let px = CGFloat(Double(CommandLine.arguments[2]) ?? 512)
let symbolName = CommandLine.arguments[3]

guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) else {
  fputs("无法创建 SF Symbol: \(symbolName)\n", stderr)
  exit(2)
}

let config = NSImage.SymbolConfiguration(pointSize: px * 0.62, weight: .regular)
let configured = image.withSymbolConfiguration(config) ?? image

let rect = NSRect(x: 0, y: 0, width: px, height: px)
let rep = configured.bestRepresentation(for: rect, context: nil, hints: nil)

let target = NSImage(size: NSSize(width: px, height: px))
target.lockFocus()
NSColor.clear.set()
NSBezierPath(rect: rect).fill()
rep?.draw(in: rect)
target.unlockFocus()

guard let data = target.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let png = bitmap.representation(using: .png, properties: [:]) else {
  fputs("无法编码 PNG\n", stderr)
  exit(3)
}

try png.write(to: URL(fileURLWithPath: out))
SWIFT
}

if command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  echo "==> 生成 AppIcon.icns（SF Symbol）"
  SRC_PNG="$(mktemp -t vpsusage_icon).png"
  render_symbol_png "$SRC_PNG" 1024 "arrow.up.arrow.down"

  ICONSET="$(mktemp -d)"
  mkdir -p "$ICONSET/AppIcon.iconset"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$SRC_PNG" --out "$ICONSET/AppIcon.iconset/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "$sz2" "$sz2" "$SRC_PNG" --out "$ICONSET/AppIcon.iconset/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET/AppIcon.iconset" -o "${STAGING_APP}/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET" "$SRC_PNG"
else
  echo "警告: 未找到 sips/iconutil，跳过 .icns 生成"
fi

cat > "${STAGING_APP}/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>VPSUsage</string>
  <key>CFBundleDisplayName</key>
  <string>VPSUsage</string>
  <key>CFBundleIdentifier</key>
  <string>com.xz.vpsusage</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleExecutable</key>
  <string>VPSUsage</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

if [[ -f "${STAGING_APP}/Contents/Resources/AppIcon.icns" ]]; then
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "${STAGING_APP}/Contents/Info.plist" >/dev/null 2>&1 || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "${STAGING_APP}/Contents/Info.plist"
fi

DEST_PATH="${TARGET_DIR}/${APP_BUNDLE_NAME}"
if [[ -d "$DEST_PATH" && "$FORCE" -ne 1 ]]; then
  read -r -p "${DEST_PATH} 已存在，是否覆盖? [y/N] " answer
  if [[ ! "$answer" =~ ^[Yy]$ ]]; then
    echo "安装已取消"
    exit 0
  fi
fi

echo "==> 安装到 ${TARGET_DIR}"
sudo rm -rf "$DEST_PATH"
sudo ditto "$STAGING_APP" "$DEST_PATH"

echo "==> 安装完成"
echo "可通过 Launchpad 或执行以下命令启动："
echo "open \"${DEST_PATH}\""
