#!/bin/bash
# 重新生成四位牌友（随机亚洲素人）。改 Tools/make_people.py 里的 seed / 年龄 / 体型 / 衣服即可换人。
set -e
cd "$(dirname "$0")/.."
BL=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
D="$PWD/ThirdParty/MakeHuman/raw/data/usr/share/makehuman/data"; OUT=ThirdParty/MakeHuman/out
[ -f "$D/eyes/low-poly/low-poly.obj" ] || python3 -P Tools/mh_npz2obj.py "$D"
"$BL" -b --python-exit-code 1 --python Tools/make_people.py -- "$D" "$PWD/$OUT" "$@"
# 注意：四个座位现在都换成了下载的模型（见 README），这里生成的放进 ThirdParty/backup，不进 App
for n in seat0_me seat2_li; do      # 阿强用 seat3_beard（Tools/fuse_head.py）；      # 王叔现在用 seat1_suit（Tools/import_avatar.py）
  cp "$OUT/$n.usdz" ThirdParty/backup/; for k in hair brow lash; do cp "$OUT/tex_$n/${k}_a.png" "ThirdParty/backup/${n}_$k.png"; done
done
