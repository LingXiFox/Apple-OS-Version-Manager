# Apple OS Version Manager

苹果操作系统版本管理 / 时间线工具。

聚合 **版本发布时间、版本名/号、Build、IPSW 下载途径、包大小、Beta/RC/正式版通道、后台安全改进（BSI）**，以时间轴方式浏览。

## 当前状态

**Phase 3 完成**：按大版本系列分图的横向泳道路线图（iOS 18 / 26 / 27… 各一张图）。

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

## 运行

1. 用 Xcode 打开 `Apple Operation System Manage/Apple Operation System Manage.xcodeproj`
2. Run（macOS）
3. 点击工具栏 **刷新目录**（AppleDB ~40MB + 增强步骤）
4. 默认 **时间轴** 视图；可切换 **列表**

## 探活脚本

```bash
python3 scripts/p0/probe_sources.py
```

## 下一步

**Phase 4（可选）**：跨泳道分叉边、Public Beta 识别增强、滚到当前可用、导出。