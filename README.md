# NoSleep for MBP (OpenClaw 可复用安装包)

这个包用于在 macOS 上实现“防休眠守护 + SwiftBar 菜单栏开关”。

## 功能

- root 级 LaunchDaemon 持续管理 `caffeinate -s`
- 菜单栏主图标（SF Symbols）
  - 运行中：`cup.and.saucer.fill`
  - 未运行：`moon.zzz.fill`
  - 异常：`exclamationmark.triangle`
- 两个开关（原生小勾）
  - 阻止睡眠（主开关）
  - 仅插电时生效（可选）
- 状态文件 + 日志（便于排障）
- 支持开机自动启动

## 目录结构

- `install_nosleep.sh`：一键安装（含 SwiftBar 安装）
- `nosleep-daemon.sh`：核心守护脚本
- `com.local.nosleep.plist`：LaunchDaemon 配置
- `nosleep.5s.sh`：SwiftBar 插件（5 秒刷新）

## 适用环境

- macOS
- 建议已安装 Homebrew（脚本会自动尝试安装 SwiftBar）
- 需要管理员权限（sudo）

## 安装步骤（推荐）

在本目录执行：

```bash
bash ./install_nosleep.sh
```

脚本会自动完成：

1. 安装 SwiftBar（若未安装）
2. 安装 SwiftBar 插件到：
   - `~/Library/Application Support/SwiftBar/Plugins/nosleep.5s.sh`
3. 安装系统守护文件：
   - `/usr/local/bin/nosleep-daemon.sh`
   - `/Library/LaunchDaemons/com.local.nosleep.plist`
4. 初始化配置与日志目录：
   - `/usr/local/etc/nosleep/`
5. 启动并验证 LaunchDaemon

## 安装后文件路径

- 守护脚本：`/usr/local/bin/nosleep-daemon.sh`
- Daemon plist：`/Library/LaunchDaemons/com.local.nosleep.plist`
- 配置文件：`/usr/local/etc/nosleep/config.conf`
- 状态文件：`/usr/local/etc/nosleep/status.json`
- 日志文件：`/usr/local/etc/nosleep/nosleep.log`
- SwiftBar 插件：`~/Library/Application Support/SwiftBar/Plugins/nosleep.5s.sh`

## 配置说明

`/usr/local/etc/nosleep/config.conf`

```ini
enabled=true
ac_only=false
```

- `enabled=true`：启用防休眠
- `ac_only=true`：仅在插电时防休眠（拔电自动关闭）

## 运行逻辑（核心）

每 5 秒循环：

1. 读取配置
2. 检测电源状态（AC/Battery）
3. 判定是否应防休眠：
   - `should_prevent = enabled AND (!ac_only OR on_ac)`
4. 启停 `caffeinate -s`
5. 写入 `status.json`
6. 记录日志（超过 1MB 自动轮转，保留最近 500 行）

## 验证命令

```bash
sudo launchctl print system/com.local.nosleep | sed -n '1,80p'
pgrep -x caffeinate
cat /usr/local/etc/nosleep/status.json
tail -n 50 /usr/local/etc/nosleep/nosleep.log
```

## 常见操作

### 重启服务

```bash
sudo launchctl kickstart -k system/com.local.nosleep
```

### 停止服务

```bash
sudo launchctl bootout system /Library/LaunchDaemons/com.local.nosleep.plist
```

### 卸载

```bash
sudo launchctl bootout system /Library/LaunchDaemons/com.local.nosleep.plist || true
sudo rm -f /Library/LaunchDaemons/com.local.nosleep.plist
sudo rm -f /usr/local/bin/nosleep-daemon.sh
# 可选：保留日志；若要彻底删除再执行：
# sudo rm -rf /usr/local/etc/nosleep
rm -f "$HOME/Library/Application Support/SwiftBar/Plugins/nosleep.5s.sh"
```

## 给其他 OpenClaw 的复用方式

把整个 `nosleep-deploy/` 目录拷过去，然后执行：

```bash
cd nosleep-deploy
bash ./install_nosleep.sh
```

即可完成安装。若对方没有 Homebrew，先安装 Homebrew 再运行。