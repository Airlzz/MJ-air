#!/bin/bash
# Rocketbox 原始文件（ThirdParty/Rocketbox/raw/<人物>）→ MahjongApp/Characters/p_<编号>.*
# 用法：Tools/convert_people.sh [编号…]，不写就全部重做。一次跑 3 个。
set -euo pipefail
cd "$(dirname "$0")/.."
export BL=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender} OUT="$PWD/ThirdParty/Rocketbox/out" APP="$PWD/MahjongApp/Characters"
ALL="f03=Female_Adult_03 f05=Female_Adult_05 f08=Female_Adult_08 f11=Female_Adult_11 f12=Female_Adult_12 f17=Female_Adult_17 party=Female_Party_02 boss_f=Business_Female_01 teacher=Business_Female_03 chef=Chef_Female_01 nurse=Medical_Female_01
m03=Male_Adult_03 m04=Male_Adult_04 m05=Male_Adult_05 m09=Male_Adult_09 m10=Male_Adult_10 m13=Male_Adult_13 m14=Male_Adult_14 sales=Business_Male_02 fatboss=Business_Male_07 foreman=Construction_Male_02 beardy=Delivery_Male_01 doctor=Medical_Male_03 pilot=Pilot_Male_02
taozi=Sports_Female_02 wangshu=Business_Male_03 lijie=Female_Adult_14 aqiang=Male_Adult_07"
mkdir -p "$OUT/front"
one() {
  id=${1%%=*}; src="ThirdParty/Rocketbox/raw/${1#*=}"
  "$BL" -b --factory-startup --python-exit-code 1 --python Tools/convert_people.py -- "$PWD/$src" "$OUT" "$id" > "$OUT/$id.log" 2>&1 || { echo "$id 失败"; grep -E "Error|error" "$OUT/$id.log" | tail -3; return 0; }
  "$BL" -b --factory-startup --python-exit-code 1 --python Tools/sparse_face.py -- "$OUT/$id.usdz" >> "$OUT/$id.log" 2>&1 || { echo "$id 精简失败"; return 0; }
  cp "$OUT/$id.usdz" "$APP/p_$id.usdz"; cp "$OUT/$id.face" "$APP/p_$id.face"; sips -Z 256 "$OUT/thumb/$id.png" --out "$APP/p_${id}_thumb.png" > /dev/null
  for k in hair glas; do [ -f "$OUT/tex_$id/${id}_$k.png" ] && cp "$OUT/tex_$id/${id}_$k.png" "$APP/p_${id}_$k.png"; done
  for k in face body; do cp "$OUT/tex_$id/${id}_${k}_mask.jpg" "$APP/p_${id}_${k}_mask.jpg"; done
  grep EXPORTED "$OUT/$id.log"
}
export -f one
for p in $ALL; do if [ $# -eq 0 ] || [[ " $* " == *" ${p%%=*} "* ]]; then echo "$p"; fi; done | xargs -P ${JOBS:-3} -I{} bash -c 'one "$1"' _ {}
swift Tools/face_marks.swift "$OUT/front" "$APP" 2>/dev/null | grep -v " OK " || true
