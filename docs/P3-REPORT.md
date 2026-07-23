# Phase 3 完成报告

**日期**：2026-07-23  
**目标**：按大版本系列分图的横向泳道路线图 MVP  
**编译**：`xcodebuild` Debug → **BUILD SUCCEEDED**

---

## 交付

### 数据

| 项 | 说明 |
|----|------|
| `seriesMajor` / `seriesKey` | 入库字段；ingest 时解析 |
| `SeriesIdentity` | 从 version 解析 major（`26.5.2`、`27.0 beta 4`…） |
| `RoadmapLane` | 开发者 / 公测 / 正式 / 后台安全 |
| `RoadmapSeriesBuilder` | 列系列 → 构图 → 布局（时间 X + 间距防重叠） |

未重新刷新时，UI 仍可按 `version` **即时解析**系列，不必等字段回填。

### UI

| 项 | 说明 |
|----|------|
| 默认视图 | **路线图** |
| 侧栏 | 平台（iOS/iPadOS/macOS）+ **系列列表**（一张图一项） |
| 主区 | 横向滚动四泳道 + 顺序箭头 + 节点卡片 |
| 点选 | 右侧详情不变 |
| 列表 / 目录时间线 | 仍保留（辅助） |

### 约束落实

- **不会**把全历史画进一张图  
- 切换 `iOS/26` 与 `iOS/18` = 换图  
- 公测：版本文案启发式；否则落在开发者泳道  

---

## 使用

1. Run → 若本地已有数据，侧栏应出现系列（如 iOS 27、26…）  
2. 若系列为空或无 `series` 字段：点 **刷新目录** 一次  
3. 点系列 → 横向拖动画布 → 点卡片看详情  

---

## 未做（P4）

- 跨泳道分叉边（Dev→公测→正式）  
- 更稳的 Public Beta 识别  
- 滚到「当前可用」、导出图  

---

## 文件

```
Models/SeriesIdentity.swift
Services/RoadmapSeriesBuilder.swift
Views/SeriesRoadmapView.swift
Models/FirmwareRelease.swift   (+ series fields)
ContentView.swift              (路线图为主)
FirmwareIngestor.swift         (写入 series)
```
