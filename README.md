# Apple OS Version Manager

面向 macOS 27 的苹果操作系统版本路线图工具。

聚合版本发布日期、版本号、Build、IPSW 下载、包大小、Beta/RC/正式版通道与后台安全改进（BSI），并按大版本系列展示为可缩放、可跳转的横向时间轴。

![iOS 26 系列路线图：开发者测试版 / 公测版 / 正式版 / 后台安全补丁](./docs/screenshots/ios26-roadmap-verified.jpg)

## 截图

**开发者 ↔ 公测对齐**（同 Build 跨泳道虚线）

![iOS 27 公测对齐](./docs/screenshots/align-public-glass.jpg)

**侧栏系列目录 · 多平台切换**

![侧栏系列目录与多平台切换](./docs/screenshots/glass-fullscreen-roadmap.jpg)

## 功能

- 覆盖 iOS、iPadOS、macOS、watchOS、tvOS、visionOS、AirPods 与 audioOS
- 开发者测试版、正式版及后台安全补丁分泳道展示
- 左侧版本目录搜索与节点定位，画布支持拖动、滚轮缩放和连续节点切换
- 节点详情展示发布日期、签名状态、设备兼容性与 IPSW/OTA 下载入口
- 启动时自动增量同步，并利用 ETag 与 Last-Modified 减少重复下载
- 原生 SwiftUI Liquid Glass 界面，支持浅色与深色外观

| 文档 | 内容 |
|------|------|
| [docs/PLAN.md](./docs/PLAN.md) | 产品计划与分期（v0.5） |
| [docs/ROADMAP-TIMELINE.md](./docs/ROADMAP-TIMELINE.md) | 系列泳道路线图定义 |
| [docs/P3-REPORT.md](./docs/P3-REPORT.md) | P3 报告 |
| [docs/api-contract.md](./docs/api-contract.md) | 字段映射 |
| [docs/P0-REPORT.md](./docs/P0-REPORT.md) · [P1](./docs/P1-REPORT.md) · [P2](./docs/P2-REPORT.md) | 前序报告 |

## 数据源（摘要）

| 角色 | 源 | 作用 | 状态 |
|------|-----|------|------|
| 主库 | [AppleDB](https://appledb.dev/) API | 全历史、Beta/RC/BSI、IPSW URL | ✅ |
| 辅源 | [ipsw.me](https://ipsw.me/api/) v4 | 正式版秒级时间、签名抽样 | ✅ |
| 官方校验 | GDMF `gdmf.apple.com/v2/pmv` | 当前可用 + BSI | ✅ |

**侧重**：信息展示（时间轴 / 元数据）。**不做**：镜像/托管 IPSW；仅深链 Apple CDN。

## 系统要求

- macOS 27 或更高版本
- Apple Silicon Mac
- 从源码构建需要 Xcode 27 或更高版本

## 构建与运行

1. 用 Xcode 打开 `Apple Operation System Manage/Apple Operation System Manage.xcodeproj`
2. 选择 `Apple Operation System Manage` scheme
3. 在 macOS 目标上运行

也可以使用项目脚本：

```bash
./scripts/build_and_run.sh --verify   # 构建并启动验证
./scripts/build_and_run.sh build      # 仅构建
```

## 测试与探活

```bash
./scripts/run_tests.sh                # 编译生产源码并运行逻辑断言
python3 scripts/p0/probe_sources.py   # 数据源探活
```
