#!/bin/bash
# 打 App Store / TestFlight 安装包。用法：Tools/release.sh <构建号> [upload]
# 不带 upload 只在本机打包检查；带 upload 才会传给苹果。
# 打包前先复制一份干净的源码，授权不明的模型（seat3_beard*）和服务器私钥不会进去。
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD=${1:?要给构建号，每次上传都要比上次大}; MODE=${2:-check}
TEAM=${TEAM:-Z9L6APTZ94}; ID=${ID:-com.kongke.majiang}; OUT=${OUT:-build/release}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); rm -rf "$OUT/KongKe.xcarchive" "$OUT/ipa"
rsync -a --delete --exclude .git --exclude build --exclude ThirdParty --exclude .build --exclude 'seat3_beard*' --exclude 'MahjongServer/deploy' ./ "$OUT/src/"
cd "$OUT/src"
xcodebuild archive -project KongKeMahjong.xcodeproj -scheme KongKeMahjong -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$OUT/KongKe.xcarchive" -derivedDataPath "$OUT/dd" DEVELOPMENT_TEAM="$TEAM" PRODUCT_BUNDLE_IDENTIFIER="$ID" CURRENT_PROJECT_VERSION="$BUILD" \
  -allowProvisioningUpdates > "$OUT/archive.log" 2>&1 || { grep -E "error:" "$OUT/archive.log" | sort -u; exit 1; }
if find "$OUT/KongKe.xcarchive" -name 'seat3_beard*' | grep -q .; then echo "包里混进了不能分发的模型，停止"; exit 1; fi
[ "$MODE" = upload ] && DEST=upload || DEST=export
cat > "$OUT/export.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string><key>destination</key><string>$DEST</string><key>teamID</key><string>$TEAM</string>
<key>signingStyle</key><string>automatic</string><key>manageAppVersionAndBuildNumber</key><false/><key>uploadSymbols</key><true/>
</dict></plist>
P
xcodebuild -exportArchive -archivePath "$OUT/KongKe.xcarchive" -exportOptionsPlist "$OUT/export.plist" -exportPath "$OUT/ipa" -allowProvisioningUpdates > "$OUT/export.log" 2>&1 || { grep -iE "error" "$OUT/export.log" | sort -u | head; exit 1; }
echo "完成（$DEST）"; [ "$DEST" = upload ] || ls -la "$OUT/ipa"
