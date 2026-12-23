#!/bin/bash
# 把公网服务器更新到阿里云：同步源码 → 在服务器上编译 → 换上新程序 → 重启。
# 用法：MahjongServer/deploy/deploy.sh        正在打的牌局会断，重启后房间就没了。
set -euo pipefail
cd "$(dirname "$0")/../.."
HOST=${MJ_HOST:-root@8.148.233.5}
KEY=${MJ_KEY:-$HOME/.ssh/kongke_mahjong_deploy}
SSH="ssh -i $KEY -o IdentitiesOnly=yes"
rsync -az --delete -e "$SSH" --exclude .build --exclude deploy/secret MahjongCore MahjongServer "$HOST:/root/src/"
rsync -az -e "$SSH" MahjongServer/deploy/secret/cert.pem MahjongServer/deploy/secret/key.pem "$HOST:/root/secret/"
$SSH "$HOST" bash -s <<'R'
set -euo pipefail
cd /root/src/MahjongServer
/opt/swift/usr/bin/swift build -c release -j 2 --static-swift-stdlib --product mahjong-cloud
id mahjong >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin mahjong
install -d /opt/mahjong; install -d -o root -g mahjong -m 750 /etc/mahjong
install -m 640 -o root -g mahjong /root/secret/cert.pem /root/secret/key.pem /etc/mahjong/
install -m 755 .build/release/mahjong-cloud /opt/mahjong/mahjong-cloud.new
mv /opt/mahjong/mahjong-cloud.new /opt/mahjong/mahjong-cloud
install -m 644 deploy/mahjong.service /etc/systemd/system/mahjong.service
systemctl daemon-reload; systemctl enable -q mahjong; systemctl restart mahjong
sleep 2; systemctl --no-pager --lines 5 status mahjong
R
