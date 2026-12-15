#!/usr/bin/env bash
# 构建 arm64 rootfs：Ubuntu noble(minbase) + XFCE4 + 微软官方 code + Xvnc + noVNC
#
# 运行环境：x86_64 Linux（GitHub Actions ubuntu-latest），靠 qemu-user binfmt 跑 arm64。
# 本地无法直接跑（需要 root + debootstrap + qemu-aarch64-static）。
#
# 用法：
#   sudo -E bash tools/build-rootfs.sh
# 产物：./xfce4-code-arm64.tar.xz（根目录就是 rootfs 本身）
set -euo pipefail

SUITE="${SUITE:-noble}"
ARCH=arm64
MIRROR="${MIRROR:-http://ports.ubuntu.com/ubuntu-ports}"
ROOTFS="${ROOTFS:-$PWD/rootfs}"
CODE_DEB="${CODE_DEB:-https://update.code.visualstudio.com/latest/linux-deb-arm64/stable}"
OUT="${OUT:-$PWD/xfce4-code-arm64.tar.xz}"

log() { echo "==> $*"; }

log "安装构建工具"
sudo apt-get update -qq
sudo apt-get install -y -qq debootstrap xz-utils ca-certificates curl

# qemu-aarch64-static：runner 的 apt 源里 qemu-user-static 有时没有候选包，
# 直接取 multiarch/qemu-user-static 的静态二进制兜底
if ! [ -x /usr/bin/qemu-aarch64-static ]; then
  sudo apt-get install -y -qq qemu-user-static 2>/dev/null || true
fi
if ! [ -x /usr/bin/qemu-aarch64-static ]; then
  log "从 multiarch 下载 qemu-aarch64-static"
  sudo curl -fsSL -o /usr/bin/qemu-aarch64-static \
    https://github.com/multiarch/qemu-user-static/releases/latest/download/qemu-aarch64-static
  sudo chmod +x /usr/bin/qemu-aarch64-static
fi
ls -l /usr/bin/qemu-aarch64-static

# 注册 binfmt：有 binfmt-support 用它，没有就直接写 /proc
sudo update-binfmts --enable qemu-aarch64 2>/dev/null || true
if [ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]; then
  log "手动注册 binfmt_misc qemu-aarch64"
  sudo python3 - <<'PY'
open('/proc/sys/fs/binfmt_misc/register', 'w').write(
    ':qemu-aarch64:M::\x7f\x45\x4c\x46\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:'
    '\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:'
    '/usr/bin/qemu-aarch64-static:F\n')
PY
fi
ls /proc/sys/fs/binfmt_misc/ | grep -i qemu || true

log "debootstrap $SUITE/$ARCH → $ROOTFS"
sudo rm -rf "$ROOTFS"
sudo debootstrap --arch="$ARCH" --foreign --variant=minbase "$SUITE" "$ROOTFS" "$MIRROR"

log "second stage（qemu 下会慢）"
sudo cp /usr/bin/qemu-aarch64-static "$ROOTFS/usr/bin/"
sudo chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

log "写入 DNS / hosts（之后在设备上直接用这个，不依赖宿主）"
printf 'nameserver 223.5.5.5\nnameserver 114.114.114.114\n' | sudo tee "$ROOTFS/etc/resolv.conf" > /dev/null
printf '127.0.0.1 localhost\n' | sudo tee "$ROOTFS/etc/hosts" > /dev/null

log "apt 源 + 安装 XFCE4 / Xvnc / noVNC / 字体"
sudo chroot "$ROOTFS" /bin/bash -c '
set -eux
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  xfce4 xfce4-terminal dbus-x11 \
  tigervnc-standalone-server \
  novnc websockify \
  fonts-wqy-zenhei fonts-dejavu-core \
  desktop-file-utils shared-mime-info \
  ca-certificates curl wget xz-utils
apt-get clean
'

log "安装微软官方 code（arm64 .deb）"
sudo chroot "$ROOTFS" /bin/bash -c "
set -eux
curl -fsSL '$CODE_DEB' -o /tmp/code.deb
apt-get install -y /tmp/code.deb
rm -f /tmp/code.deb
apt-get clean
"

log "清理缓存"
sudo chroot "$ROOTFS" /bin/bash -c '
rm -rf /var/lib/apt/lists/* /var/cache/apt/* /tmp/* /var/tmp/*
rm -f /etc/machine-id
'

log "校验关键文件"
for f in usr/bin/code usr/bin/Xvnc usr/bin/xfce4-session usr/bin/websockify usr/share/novnc/vnc.html; do
  if [ ! -e "$ROOTFS/$f" ]; then
    echo "!! 缺少 $f" >&2
    exit 1
  fi
done

log "打包 → $OUT"
sudo rm -f "$OUT"
sudo tar -cf - -C "$ROOTFS" . | xz -T0 -6 -c > "$OUT"
ls -lh "$OUT"
