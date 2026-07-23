# Phase 2 完成报告

**日期**：2026-07-23  
**编译**：`xcodebuild` Debug macOS → **BUILD SUCCEEDED**

---

## 目标

在 P1 信息目录之上：

1. **增强元数据**：ipsw.me 秒级发布时间 + 签名；GDMF 当前可用 / BSI  
2. **时间轴视图**：按年月分组的纵向时间线（默认视图）

---

## 交付

### 服务

| 文件 | 作用 |
|------|------|
| `IPSWMeClient` | `/v4/releases` 解析正式版事件；`/v4/ipsw/{version}` 签名抽样 |
| `GDMFClient` | `/v2/pmv` → PublicAssetSets + PublicBackgroundSecurityImprovements |
| `CatalogEnricher` | 导入后合并：时间戳 / `isCurrent` / signed |
| `FirmwareIngestor.ingestCatalog` | AppleDB（0–78%）→ 增强（78–100%） |

### UI

| 能力 | 说明 |
|------|------|
| 视图切换 | 工具栏分段：**时间轴** / **列表**（默认时间轴） |
| 时间轴 | 年月分区、通道色节点、BSI 空心点、「当前」徽章 |
| 列表 | 同步「当前」徽章 |
| 详情 | 可用性行、多源脚注 |
| 侧栏 | 当前可用计数；来源 AppleDB · ipsw.me · GDMF |

### 合并规则（与契约一致）

| 字段 | 优先级 |
|------|--------|
| `releasedAt` | ipsw.me 秒级覆盖 AppleDB 日级 |
| `isCurrent` | 仅 GDMF 命中（刷新时先清零再标） |
| `signed*` | 对 GDMF 当前 marketing version 抽样 ipsw.me 刷新 |
| `sourceTag` | `appledb` → `appledb+ipsw.me` → `…+gdmf` |

增强失败**不阻断**主目录导入（toast 仍可能显示部分增强结果）。

---

## 使用

1. Run App → **刷新目录**（比 P1 稍久：多一步 releases + GDMF + 有限签名查询）  
2. 默认看 **时间轴**；可切 **列表**  
3. 带「当前」徽章的是 GDMF 公开可用条目  

---

## 未做（P3 候选）

- [ ] 时间轴 scrubber 拖动 / 视口 stagger 入场强化  
- [ ] Developer RSS → Public Beta 启发式  
- [ ] watchOS / tvOS / visionOS 全量摄取  
- [ ] 单元测试 target  
- [ ] 增量刷新（不整库清空）  

---

## 回归注意

- 已有本地库：再点一次「刷新目录」才会写入 GDMF/ipsw.me 增强  
- ipsw.me 自限：当前版本签名查询 ≤ 40 个 marketing version，间隔 150ms  
