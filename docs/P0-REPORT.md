# Phase 0 完成报告

**日期**：2026-07-23  
**工程**：macOS SwiftUI（Xcode 27，`MACOSX_DEPLOYMENT_TARGET=27.0`，SwiftData 模板）  
**产品侧重**：信息展示（时间线 + 元数据），下载仅 CDN 深链

---

## 交付物

| 路径 | 说明 |
|------|------|
| `docs/api-contract.md` | 字段映射、通道枚举、合并优先级、UI 字段表 |
| `docs/ui-design-notes.md` | 三栏 IA、时间轴动效、信息展示减法（apple-design） |
| `docs/fixtures/*` | 精简探活样例 |
| `scripts/p0/probe_sources.py` | 可复现探活脚本 |
| `docs/P0-REPORT.md` | 本报告 |

---

## 探活摘要

| 源 | 结论 |
|----|------|
| AppleDB | 正式 / Beta / RC / BSI 字段齐；IPSW size+url；RC 需 User-Agent |
| ipsw.me | 正式版秒级 `releasedate`、filesize、signed；**无 Beta**；`/releases`+RSS 可用 |
| GDMF | `PublicAssetSets` + `PublicBackgroundSecurityImprovements`（BSI `(a)`） |
| Dev RSS | 标题含 `OS + version + (build)`，可作 Beta 触发器 |

### 样例事实（探活当日）

- 正式：iOS `18.7.1` / `22H31`，IPSW ≈ 8.85 GB  
- Beta：iOS `27.0 beta 4` / `24A5390f`  
- RC：iOS `26.5 RC 2` / key `iOS;23F77-RC`  
- BSI：iOS `26.3.1 (a)` / `23D771330a`，仅 OTA ~27 MB + decryptionKey  

---

## 工程观察

- 模板：`ContentView` + `Item` 时间戳列表 → P1 替换为固件模型  
- Sandbox：已启用出站网络，适合直接拉 API  
- 品类：`public.app-category.developer-tools`  
- 设计 skills：本机 Claude skills 中有 `apple-design` 等；Grok 会话 skill 列表未挂载，已手动读取并写入 `ui-design-notes.md`

---

## 对 PLAN 的修正点

1. **AppleDB `/ios/iOS/index.json` 会混入 iPadOS keys** → 必须以 `osStr` 过滤  
2. **BSI 信息展示**应强调「后台安全更新包」而非 IPSW  
3. **首发形态已明确**：macOS 原生信息浏览 App（非先 Web）  
4. Public Beta 仍为启发式，不阻塞 P1  

---

## P1 建议入口

1. 定义 SwiftData：`FirmwareRelease` / `FirmwareAsset` / `ReleaseEvent`  
2. 最小 Ingest：AppleDB iOS + macOS 切片（或按 key 批量）→ 本地库  
3. 用 `NavigationSplitView` 列表+详情验证字段（时间轴动效放 P2/P3）  
4. 合并 ipsw.me `releasedate`/`signed` 为增强字段  

重跑探活：

```bash
python3 scripts/p0/probe_sources.py
```
