# NoSleep for MBP (OpenClaw 可复用安装包)

这个包用于在 macOS 上实现"防休眠守护 + SwiftBar 菜单栏开关"。

## 功能

- root 级 LaunchDaemon 通过 `pmset -a disablesleep` 管理系统睡眠
- **阻止所有睡眠**，包括合盖 (Clamshell Sleep)、空闲睡眠等
- 菜单栏主图标（SF Symbols）
  - 运行中：`cup.and.saucer.fill`
  - 未运行：`moon.zzz.fill`
  - 异常：`exclamationmark.triangle`
- 两个开关（原生小勾）
  - 阻止睡眠（主开关）
  - 仅插电时生效（可选）
- 状态文件 + 日志（便于排障）
- 支持开机自动启动
- Daemon 退出时自动恢复睡眠能力（安全保障）

## 原理

与旧版 `caffeinate -s`（只能防空闲睡眠）不同，本版使用 `pmset -a disablesleep 1` 写入系统级电源设置，可阻止包括合盖在内的所有睡眠。Daemon 每 5 秒检查一次，确保设置未被外部重置。

## 目录结构

- `install_nosleep.sh`：一键安装（含 SwiftBar 安装）
- `nosleep-daemon.sh`：核心守护脚本
- `com.local.nosleep.plist`：LaunchDaemon 配置
- `nosleep.5s.sh`：SwiftBar 插件（5 秒刷新）

## 适用环境

- macOS (Apple Silicon / Intel)
- 建议已安装 Homebrew（脚本会自动尝试安装 SwiftBar）
- 需要管理员权限（sudo）
- 兼容充电管理软件（AlDente 等）：不影响 AC/Battery 电源检测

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
- `ac_only=true`：仅在插电时防休眠（拔电自动恢复睡眠）

## 运行逻辑（核心）

每 5 秒循环：

1. 读取配置
2. 检测电源状态（AC/Battery）
3. 判定是否应防休眠：
   - `should_prevent = enabled AND (!ac_only OR on_ac)`
4. 与当前 `disablesleep` 系统状态对比，不一致时写入
5. 周期性验证：即使状态"应该一致"，也检查是否被外部重置
6. 写入 `status.json`
7. 记录日志（超过 1MB 自动轮转，保留最近 500 行）

## 安全机制

- **Daemon 退出时自动 `disablesleep 0`**：防止卸载/崩溃后系统永远不睡眠
- **外部重置检测**：每 5 秒检查系统状态，被其他程序/更新重置后自动修复
- **状态文件原子写入**：先写 `.tmp` 再 `mv`，防止读到半写状态

## 验证命令

```bash
sudo launchctl print system/com.local.nosleep | sed -n '1,80p'
pmset -g | grep disablesleep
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

## 版本历史

- **v2.0** (2026-02-17): 改用 `disablesleep` 方案，阻止合盖睡眠
- **v1.0** (2026-02-13): 初版，使用 `caffeinate -s` 方案
