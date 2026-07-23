# UI 设计笔记（信息展示向 · macOS）

> 对齐工程：SwiftUI macOS App + SwiftData  
> **路线图终局**：按大版本系列分图的横向泳道图 — 详见 `docs/ROADMAP-TIMELINE.md`  
> 产品重心：讲清「这一代系统怎么演进」— 不是下载管理器，也不是全历史一张巨图

---

## 1. 产品一句话

> **每个大版本系列一张图**（iOS 18 / 26 / 27…），用横向泳道展示 Dev / 公测 / 正式 / 后台安全补丁的演进；点节点看元数据与 IPSW 外链。

**主任务**：选系列 → 读泳道图 → 点节点 → 外链说明/固件。  
**非任务**：全库一张图、刷机、托管 IPSW。

---

## 2. 信息架构（三栏 · 修订）

```text
┌──────── Sidebar ────────┬──────── 系列路线图 ────────┬──────── Detail ────────┐
│ 平台                     │  系列切换 27 | 26 | 18 …   │  版本标题 / 徽章        │
│ 系列列表                 │  横向时间 · 四泳道 · 卡片  │  Build · 日期 · 大小   │
│ 模式：路线图 | 目录      │  同泳道箭头（跨泳道 P4）   │  IPSW 外链 · notes     │
│ 来源脚注                 │                            │                        │
└─────────────────────────┴────────────────────────────┴────────────────────────┘
```

| 区域 | 职责 | 克制原则 |
|------|------|----------|
| Sidebar | 平台 + **系列**（回答「看哪一代」） | 系列列表按 major 倒序；默认最新 |
| 主区·路线图 | **仅当前系列**的泳道图 | 绝不渲染其它系列节点 |
| 主区·目录 | 全库列表检索（P1/P2 资产） | 辅助，不是主叙事 |
| Detail | 单版本事实表 | 与模式无关，统一组件 |

Wayfinding：我在哪个 OS？**哪一代系列？** 哪条泳道？点的是哪一 build？
---

## 3. 视觉 token（平台优先）

信息工具走 **系统材质 + 语义色**，避免花哨品牌渐变抢数据。

| Token | 建议 |
|-------|------|
| 字体 | SF Pro（系统）；Build 用 `.monospaced` / `.monospacedDigit` |
| 字号层级 | 标题 `title2`–`title`；元数据 `subheadline`/`caption`；时间轴次要 `caption2` |
| 材质 | Sidebar / 工具栏：`.sidebar` / `.ultraThinMaterial`；内容区实底保证表格对比度 |
| 通道色（语义，Light/Dark 各验） | 正式=系统蓝/主色；Beta=橙；RC=紫；BSI=青绿；未签名=次要灰 |
| 密度 | 时间轴节点紧；详情区疏 — **密度编码优先级** |

`frontend-design` 提醒：编号标记只在「真是序列」时用。时间轴本身已是序列 → 用**日期刻度**，不要再套 01/02/03 装饰编号。

---

## 4. 时间轴交互（apple-design 落地）

主人要的「时间轴推进」映射到：

| 术语 | 用法 |
|------|------|
| **Stagger** | 进入视口时节点依次 fade+轻微 translate，步长 ~30–50ms |
| **Scrub** | 底部/侧边时间滑杆 1:1 拖动；松手后弹簧贴近日边界 |
| **Rubber-banding** | 滚到时间轴两端阻尼，不硬切 |
| **Interruptible spring** | 滚动/筛选中断动画；SwiftUI `animation(.spring(...), value:)` 从当前状态起步 |
| **Reduced motion** | `accessibilityReduceMotion` → 取消 stagger，改为瞬时切换或 200ms opacity |

**默认弹簧（无手势动量时）**：近 critical damping，少弹跳。  
**仅在 flick 滚动惯性场景**可略带 overshoot。

信息优先 → 动画服务**方位感**（我往过去/未来滑），不服务装饰。

### 节点内容（最小可读）

```text
●  26.5.2                    [正式]
   23F84 · 2026-06-29 · 10.4 GB
```

选中：左侧 accent bar 或加粗 + Detail 同步。  
BSI：空心点或小盾牌图标，轨道可下沉半行，避免与完整版抢视线。

---

## 5. 详情面板（事实优先）

顺序（F 型扫视）：

1. **版本名** + 通道徽章 +「当前可用」（GDMF）
2. Build（可点复制）· 发布日期时间
3. 包类型摘要：IPSW 大小 / 仅 OTA（BSI）
4. 主要动作：**在浏览器打开 IPSW**（`Link` / `openURL`）— 样式用 secondary/bordered，避免「大下载按钮」误导为应用内下载
5. 发行说明 · 安全说明（外链）
6. 支持设备（`DisclosureGroup`，默认收起）
7. 数据来源一行 caption

空态：未选中 → 「在时间轴中选择一个版本」+ 简短产品说明。  
错误：源失败 → 说明缓存仍可浏览 +「重试刷新」。

文案：句子式、主动、具体（「在浏览器中打开 IPSW」而非「提交/下载」）。

---

## 6. 与「信息展示」一致的减法

| 做 | 不做 |
|----|------|
| 通道图例、时间筛选、搜索 build/版本 | 下载进度条、多任务队列 |
| 外链 Apple CDN / support.apple.com | 应用内保存固件 |
| 签名徽章 | 伪装官方 Software Update |
| 来源脚注 | 夸张的营销插画占首屏 |

Purpose（apple-design 原则）：每一控件问「是否帮助理解版本事实？」——否就删。

---

## 7. SwiftUI 结构草图（P2 参考，非 P0 实现）

```text
App
 └─ RootView (NavigationSplitView)
     ├─ SidebarView (platforms + channel filters)
     ├─ TimelineView (LazyVStack/Canvas + preference scroll)
     └─ DetailView (FirmwareRelease)
Data
 └─ FirmwareRepository (actor) ← ingest later
     └─ SwiftData models (replace template Item)
```

模板自带的 `Item` + 增删时间戳列表：**P1 起替换为版本模型**，勿在其上堆业务。

---

## 8. 无障碍与沙盒

- 已开：App Sandbox + **Outgoing Network**（工程已配置）→ 可拉 API、开外链
- VoiceOver：节点 `accessibilityLabel` = 「iOS 26.5.2 正式版，Build 23F84，6 月 29 日」
- 动态字体：时间轴允许换行，不截断版本号
- 对比度：通道色不只靠颜色，叠加文字徽章（「Beta」「BSI」）

---

## 9. 下一视觉里程碑

| 阶段 | 交付 |
|------|------|
| P1 | 数据进 SwiftData；列表级浏览即可 |
| P2 | 三栏 + 通道色 + 详情事实表 |
| P3 | 时间轴 stagger / scrubber / BSI 次轨道 |

P0 只定契约与设计约束，不写正式 UI。
