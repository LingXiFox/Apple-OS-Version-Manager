# Phase 1 完成报告

**日期**：2026-07-23  
**目标**：SwiftData 模型 + AppleDB 摄取 + 列表/详情信息浏览  
**编译**：`xcodebuild` Debug macOS → **BUILD SUCCEEDED**

---

## 交付

### 数据层

| 类型 | 说明 |
|------|------|
| `FirmwareRelease` | 版本主记录（os/version/build/channel/日期/签名/notes） |
| `FirmwareAsset` | IPSW/OTA 等外链与大小（级联删除） |
| `IngestSnapshot` | 上次刷新状态 |
| `ReleaseChannel` / `OSPlatform` | 通道与平台枚举 + 推导规则 |

### 摄取

| 组件 | 说明 |
|------|------|
| `AppleDBClient` | `main.json.gz` 下载（带 UA） |
| `GzipDecompressor` | zlib gzip 解压 |
| `FirmwareIngestor` | 清空 → 导入 iOS 切片（含 iPadOS）+ macOS → 进度回调 |

- 通道：`bsi > rsr > rc > beta > release`（跳过 internal）
- 资产：每版本最多 8 IPSW + 3 OTA（信息展示够用）
- BSI 不展示 decryptionKey 明文

### UI（信息展示）

三栏 `NavigationSplitView`：

1. **筛选**：平台 / 通道 / 本地条数 / 来源脚注  
2. **列表**：按发布日倒序；搜索 version/build；通道色点  
3. **详情**：版本事实表、包大小、Safari 打开 CDN、发行/安全说明外链  

工具栏 **刷新目录**：下载并导入（iOS 目录 gzip ~36MB，macOS ~4MB）。

---

## 未做（留给 P2/P3）

- [ ] ipsw.me 秒级时间 / signed 合并  
- [ ] GDMF `isCurrent` + BSI 官方校验  
- [ ] 时间轴推进动效 / scrubber  
- [ ] watchOS / tvOS / visionOS 摄取  
- [ ] Public Beta 启发式  
- [ ] 单元测试 target  

---

## 使用

1. Xcode 打开工程，Run  
2. 点 **刷新目录**，等待导入完成  
3. 用左侧筛选 + 搜索浏览；详情里外链打开 IPSW  

---

## 结构

```
Apple Operation System Manage/
  Models/
  Services/
  Views/
  ContentView.swift
  Apple_Operation_System_ManageApp.swift
```
