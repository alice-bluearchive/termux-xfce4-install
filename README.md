# XFCE4 Desktop（原 termux-xfce4-install）

把一整套 **XFCE4 桌面 + 微软官方 VS Code** 装进一个 Android 应用：
不需要 Termux、不需要 root —— 应用内置 proot，自己在容器里拉起 Ubuntu、XFCE4 和官方 `code`，
画面经 Xvnc → noVNC 直接显示在应用内。

> 这条路线追求「原版」：桌面版 `code` 是微软官方 `.deb` 里的 Electron 应用，
> 不是 code-server 的网页版。代价是慢（proot + VNC），不用期待流畅。

## 它是怎么跑的

```
Android 应用
 └─ proot（内置，386 KB，bionic 构建）
     └─ Ubuntu 24.04 arm64 rootfs（自行导入）
         ├─ Xvnc :1                      tigervnc，自带 X server
         ├─ dbus-launch + xfce4-session  XFCE4 桌面
         ├─ code                         微软官方 deb 的 Electron 桌面版
         └─ websockify + noVNC           5901 → 6080
              └─ GeckoView 加载 http://localhost:6080/vnc.html
```

启动时 Electron 必须带这几个参数（缺一个就崩）：

```
code --no-sandbox --disable-gpu --disable-dev-shm-usage
```

- `--no-sandbox`：Chromium 的 SUID sandbox 在 proot 里没有 setuid
- `--disable-gpu`：没有 GL，软渲染
- `--disable-dev-shm-usage`：`/dev/shm` 太小

## 安装与使用

1. 安装 `app-debug.apk`（arm64-v8a，Android 8.0+，预留 2 GB 空间）
2. 准备 rootfs（见下节），在应用里点「导入 rootfs」
3. 点「启动桌面」，等 20–60 秒，自动进入 VNC 画面

## rootfs 里需要什么

一个 arm64 的 Ubuntu / Debian 根文件系统，装好：

| 组件 | 包 | 用途 |
|---|---|---|
| X server | `tigervnc-standalone-server` | 提供 `Xvnc` |
| 桌面 | `xfce4`、`dbus-x11` | XFCE4 会话 |
| 中文字体 | `fonts-noto-cjk`（可选） | 中文显示 |
| VNC 网页 | `novnc`、`websockify` | noVNC 与端口转发 |
| 官方 code | 微软的 arm64 `.deb` | 桌面版 VS Code |

参考命令（在 Termux 的 proot-distro Ubuntu 里）：

```bash
apt update
apt install -y xfce4 dbus-x11 tigervnc-standalone-server novnc websockify wget fonts-noto-cjk
wget -O /tmp/code.deb https://update.code.visualstudio.com/latest/linux-deb-arm64/stable
apt install -y /tmp/code.deb
apt clean && rm -rf /var/cache/apt/* /tmp/*
```

打包（根目录就是 rootfs 本身，不要多套一层）：

```bash
cd /path/to/rootfs
tar -cJf /sdcard/Download/rootfs.tar.xz .
```

仓库里 `termux/` 目录是原来的 Termux 脚本方案（install.sh / xfce4.sh / verify.sh / start），
可以继续用来在 Termux 里生成和调试 rootfs；应用不再依赖 Termux。

## 从源码构建

需要 JDK 17+、Android SDK（compileSdk 36）。

```bash
./gradlew assembleDebug
# → app/build/outputs/apk/debug/app-debug.apk
```

`tools/fetch-proot.py` 从 Termux 官方源拉 proot 及依赖到 `assets/proot/`（386 KB）：

```bash
python tools/fetch-proot.py
```

## 已知限制

- **VNC 是像素级传输**：滚动、输入 100–300 ms 延迟
- **Android 12+ 的 phantom 进程限制**：Electron + Xvnc + XFCE 可能超过 32 个子进程，
  需要开发者选项里开「停用子进程限制」
- **内存**：Electron 桌面版 500 MB 起，建议 12 GB 机型
- 没有音频、没有 GPU 加速
- `targetSdk` 锁 28：29+ 会禁止执行 files/ 下的 proot 二进制

## 许可

MIT（见 LICENSE）。运行时包含的 code-server / GeckoView / Termux 组件遵循各自许可证。
