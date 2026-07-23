# Apple OS Version Manager — 产品计划与可行性确认

> 状态：**P3 完成** · 草案 v0.5 · 2026-07-23  
> 系列泳道路线图 MVP 已落地（分图：18 / 26 / 27…）  
> 定义：`docs/ROADMAP-TIMELINE.md` · 报告：`docs/P3-REPORT.md`

---

## 1. 产品目标

做一个 **Apple 操作系统版本管理 / 时间线** 应用，让用户能：

| 能力 | 说明 |
|------|------|
| 全平台版本目录 | iOS / iPadOS / macOS / watchOS / tvOS / visionOS（可选 audioOS / bridgeOS） |
| 时间轴推进 | 按发布时间横向或纵向推进，支持筛选通道与平台 |
| 版本元数据 | 版本名、版本号、Build、发布日期、包大小 |
| IPSW 下载途径 | 深链到 Apple CDN（不自托管固件） |
| 发布通道 | Developer Beta · Public Beta · RC · 正式版 |
| 后台安全改进 | RSR 历史 + BSI（Background Security Improvements） |
| 安全说明 | 链到官方 Security Notes / Release Notes |

**明确不做（v1）**

- 不镜像、不代理、不托管 IPSW / OTA 二进制
- 不做设备刷机 / restore 流程（可后续接 `ipsw` CLI）
- 不保证官方 SLA；数据为社区 + 公开源聚合

---

## 2. 可行性总评

**结论：技术上可行，建议做。**

没有 Apple 官方「全历史固件 + Beta」单一 API，但用 **三源聚合** 可覆盖主人列出的几乎全部需求。

| 功能 | 可行性 | 主数据源 |
|------|--------|----------|
| 正式版发布时间线 | ✅ 高 | AppleDB + ipsw.me |
| IPSW URL + 包大小 | ✅ 高 | AppleDB `sources` / ipsw.me `url`+`filesize` |
| 版本名 / 版本号 / Build | ✅ 高 | 两源均有 |
| Dev Beta / RC | ✅ 高 | **仅 AppleDB**（ipsw.me 无 Beta） |
| Public Beta 严格区分 | ⚠️ 中低 | 常并入 `beta:true`，需启发式 + RSS 标题 |
| 后台安全改进 BSI | ✅ 中高 | GDMF 官方 + AppleDB `bsi` |
| RSR 历史 | ✅ 中 | AppleDB `rsr`（样本少但结构在） |
| 签名状态（是否可恢复） | ✅ 高 | ipsw.me / AppleDB `signed` |
| 实时秒级推送 | ⚠️ 中 | 无官方 webhook，靠轮询 RSS/index |
| 合规地「提供 Beta 下载」 | ⚠️ 产品边界 | 只链公开 CDN + 免责声明，不托管 |

**最大风险不在技术，而在：社区 API 依赖 + Beta 合规边界。**

---

## 3. 数据源与接口确认

### 3.1 推荐架构：主 / 辅 / 官方校验

```
┌──────────────────────────┐
│  AppleDB (主库)          │  全历史 · Beta/RC/RSR/BSI · URL · notes
│  api.appledb.dev         │
└────────────┬─────────────┘
             │
┌────────────▼─────────────┐
│  ipsw.me API v4 (辅)     │  正式版 · 秒级时间 · signed · RSS
│  api.ipsw.me/v4          │
└────────────┬─────────────┘
             │
┌────────────▼─────────────┐
│  GDMF + Dev RSS (校验)   │  当前可用正式版/BSI · Beta 公告触发
│  gdmf.apple.com · RSS    │
└──────────────────────────┘
```

| 角色 | 源 | 用途 |
|------|-----|------|
| **主库** | AppleDB | 全 OS、通道分类、IPSW/OTA URL、体积、changelog 链接 |
| **辅源** | ipsw.me v4 | 正式版签名、精确发布时间、`/releases` 时间线、RSS |
| **官方当前态** | GDMF `/v2/pmv` | 当前公开可更新版本 + BSI 列表 |
| **Beta 发现** | Developer Releases RSS | 新 Beta 标题/build 触发增量拉取 |

**不要当主源**

- `ipsw.dev` / `ipswbeta.dev`：无稳定公开 API，站方不欢迎抓取
- 仅 GDMF：无历史、无下载 URL、无 Beta

---

### 3.2 AppleDB（主库）

| 项 | 内容 |
|----|------|
| Base | `https://api.appledb.dev` |
| 文档 | https://github.com/littlebyteorg/appledb/blob/main/API.md |
| 许可 | MIT |
| CORS | `Access-Control-Allow-Origin: *`（可直连前端，仍建议后端缓存） |

**关键路径**

| 路径 | 用途 |
|------|------|
| `/ios/index.json` | 全量 key：`{osStr};{build}` |
| `/ios/{osStr};{build}.json` | 单 build 详情 |
| `/ios/{osType}/main.json.gz` | 按 OS 切片全量（推荐日更缓存） |
| `/device/main.json` 等 | 设备与分组 |

**通道相关字段（实测可用）**

| 字段 | 含义 |
|------|------|
| `beta` | Beta |
| `rc` | Release Candidate |
| `rsr` | Rapid Security Response（历史） |
| `bsi` | Background Security Improvements |
| `version` | 如 `27.0 beta 4`、`26.3.1 (a)` |
| `build` / `released` | Build 与发布日（多为日期级） |
| `sources[]` | `type`: ipsw / ota / installassistant… |
| `sources[].links[].url` | Apple CDN |
| `sources[].size` | 包大小 |
| `releaseNotes` / `securityNotes` | 官方文档 URL |
| `signed` / `deviceMap` | 签名与设备映射 |

**体量参考（index 量级，会增长）**  
macOS ~3k · iOS ~1.7k · watchOS ~1k · tvOS ~1k · visionOS ~0.3k 条；`main.json.gz` 可达数十 MB，需 gzip + 本地落库。

---

### 3.3 ipsw.me API v4（辅源）

| 项 | 内容 |
|----|------|
| Base | `https://api.ipsw.me/v4` |
| 文档 | https://ipsw.me/api/ · Swagger：`/v4/docs/swagger.json` |
| 限流 | 文档写 fair use；无公开精确数字 → **自限 1–2 rps + 强缓存** |

**关键路径**

| 路径 | 用途 |
|------|------|
| `GET /devices` | 设备列表 |
| `GET /ipsw/device/{identifier}` | 某设备全部 IPSW |
| `GET /ipsw/{identifier}/{buildid}` | 单条元数据 |
| `GET /ipsw/{version}` | 按营销版本 |
| `GET /releases` | 按日发布汇总（时间线骨架） |
| `GET /timeline.rss` | 新版本 RSS |
| `GET /ota/...` | OTA 对等 |

**字段**：`version`, `buildid`, `url`, `filesize`, `md5/sha1/sha256`, `releasedate`（ISO 秒级）, `uploaddate`, `signed`

**硬缺口**：不含 Developer/Public Beta IPSW（实测 Beta build → 404）。

---

### 3.4 Apple 官方源

| 源 | URL / 说明 | 能拿到 | 拿不到 |
|----|------------|--------|--------|
| **GDMF** | `https://gdmf.apple.com/v2/pmv` | 当前公开 `ProductVersion` / `Build` / `PostingDate` / `SupportedDevices`；`PublicBackgroundSecurityImprovements`（BSI，含 `(a)` 后缀） | 下载 URL、体积、Beta、完整历史 |
| **Developer RSS** | `https://developer.apple.com/news/releases/rss/releases.rss` | Beta/RC 公告标题与时间 | IPSW URL |
| **BSI 说明** | https://support.apple.com/en-us/102657 | 产品语义（自较新系统起的后台安全改进） | 机器列表 API（用 GDMF） |
| **Security 列表** | support.apple.com 安全更新页 | 人工可读 | 无稳定 bulk API |

**GDMF 注意**

- 实现用 **GET**（部分环境 HEAD 行为不一致）
- MDM 部署文档确认其为官方 Software Lookup Service
- 不能当全历史库

---

### 3.5 字段能力矩阵

| 字段 | AppleDB | ipsw.me | GDMF |
|------|---------|---------|------|
| 发布日期 | 日期级 `released` | **秒级** `releasedate` | `PostingDate` |
| 版本名/号 | ✅ | ✅ | ✅ |
| Build | ✅ | ✅ | ✅ |
| IPSW URL | ✅ | ✅ | ❌ |
| 包大小 | ✅ `size` | ✅ `filesize` | ❌ |
| Beta / RC | ✅ | ❌ | ❌ |
| RSR / BSI | ✅ | ❌ | BSI ✅ |
| 安全说明 URL | ✅ | ❌ | ❌ |
| 签名状态 | ✅ | ✅ | 间接 |
| 设备支持 | ✅ | 按 identifier | ✅ |

**合并策略（规范化键）**

```
unique_key = osStr + "|" + build + "|" + channel_hint
channel    = derive(beta, rc, rsr, bsi, version string, RSS title)
released_at = prefer(ipsw.me.releasedate) else AppleDB.released else GDMF.PostingDate
size/url   = prefer Apple CDN link from AppleDB.sources, else ipsw.me.url
signed     = merge(ipsw.me.signed, AppleDB.signed) with short TTL refresh
```

---

### 3.6 Public Beta vs Developer Beta

| 现实 | 产品策略 |
|------|----------|
| AppleDB 多数仅 `beta:true`，不拆 Public/Dev | v1：统一展示为 **Beta**，子标签尽力标注 |
| RSS 标题常含 “Public Beta” / “Developer Beta” | 用 RSS + 版本字符串启发式打标签 |
| 无法 100% 机器分类时 | UI 标注「通道推断，以 Apple 公告为准」 |

---

## 4. 合规与产品边界（必须写进产品）

**可做**

- 展示元数据（版本、build、日期、设备、大小）
- **深链**到 `updates.cdn-apple.com` / `appldnld.apple.com`（用户直连 Apple）
- 链接官方 Release / Security Notes
- 消费 GDMF 与公开 RSS
- 使用 AppleDB（MIT，保留归属）

**不做**

- 再托管 / 镜像 IPSW 二进制
- 用开发者账号抓私有 Beta 包再分发
- 抓取禁止抓取的第三方站当 API

**应用内文案建议**

- 数据来源脚注：AppleDB · ipsw.me · Apple GDMF
- Beta：安装需加入 Apple Beta / Developer Program
- 免责：非 Apple 官方产品；签名状态有时效

---

## 5. 目标架构

### 5.1 逻辑分层

```
┌─────────────────────────────────────────┐
│  Client（macOS / Web / 后续 iOS）        │
│  · 时间轴 UI · 筛选 · 详情 · 外链下载    │
└──────────────────┬──────────────────────┘
                   │ HTTPS JSON
┌──────────────────▼──────────────────────┐
│  App API（自建）                         │
│  · /timeline · /releases · /devices     │
│  · /firmware/:os/:build                 │
└──────────────────┬──────────────────────┘
                   │
┌──────────────────▼──────────────────────┐
│  Ingest Worker                           │
│  · 定时拉 AppleDB / ipsw.me / GDMF / RSS │
│  · 归一化 · 去重 · 通道推断 · 事件表     │
└──────────────────┬──────────────────────┘
                   │
┌──────────────────▼──────────────────────┐
│  Local DB（SQLite 起步 / Postgres 可扩） │
│  · releases · firmwares · devices       │
│  · source_snapshots · ingest_log        │
└─────────────────────────────────────────┘
```

### 5.2 推荐数据表（草案）

```text
os_platforms     (id, name, sort)                    -- iOS, macOS, ...
release_channels (id, key, label)                    -- release, beta, public_beta, rc, rsr, bsi
devices          (identifier, name, platform, ...)
firmwares (
  id, os, version, build, unique_key,
  channel, released_at, marketing_name,
  signed, is_current,                                -- is_current 来自 GDMF
  release_notes_url, security_notes_url,
  source_priority, raw_refs jsonb
)
firmware_assets (
  id, firmware_id, type,                             -- ipsw | ota | installassistant
  url, size_bytes, hashes jsonb, device_identifiers[]
)
release_events (
  id, occurred_at, os, version, build, channel,
  title, firmware_id, detected_from                    -- rss | appledb_diff | gdmf | ipsw_releases
)
```

### 5.3 摄取节奏

| 任务 | 频率 | 动作 |
|------|------|------|
| AppleDB index / OS main.gz | 每 6–24h | 全量或 diff keys |
| 单 build 详情 | 按需 / 新 key 触发 | 写 firmwares + assets |
| ipsw.me `/releases` 或 `timeline.rss` | 15–60 min | 正式版事件 |
| Developer RSS | 15–60 min | Beta/RC 事件 → 拉 AppleDB |
| GDMF | 30–60 min | 标记当前可用 + BSI |
| signed 刷新 | 数小时 | 短 TTL 更新 |

**禁止**：无缓存高频扫「全设备 × 全版本」ipsw.me。

### 5.4 主体验：按系列分图的泳道路线图

**详细定义见 [`docs/ROADMAP-TIMELINE.md`](./ROADMAP-TIMELINE.md)。** 摘要：

| 原则 | 说明 |
|------|------|
| **分图** | 一张图只服务一个系列：`iOS/18`、`iOS/26`、`iOS/27`… 绝不把全历史塞一张图 |
| **横轴** | 时间（`releasedAt`） |
| **纵轴** | 泳道：开发者测试版 · 公测版 · 正式版 · 后台安全补丁 |
| **节点** | 版本名 + Build 卡片 |
| **边** | 同泳道顺序边（P3）；跨泳道分叉（P4） |
| **切换** | 侧栏/顶栏选系列；平台与系列解耦 |

**目录模式**（P1/P2 列表）：全库检索辅助，不是主时间轴。

数据补强：`seriesMajor` / `seriesKey` / `RoadmapLane` + 内存图 `RoadmapSeriesBuilder`。

---

## 6. 技术栈（已定）

| 层 | 选择 |
|----|------|
| 客户端 | **macOS SwiftUI**（已建工程） |
| 存储 | **SwiftData** 本地 |
| 网络 | URLSession；外链 Apple CDN |
| 路线图渲染 | 单系列 SwiftUI + Path/Canvas（节点量可控） |

不优先 Web/独立后端。下载只深链，不托管。

---

## 7. 分期交付

### Phase 0 — 接口探活与契约 ✅

- [x] 探活脚本与 fixtures  
- [x] `api-contract.md`  

### Phase 1 — 本地数据管道 MVP ✅

- [x] SwiftData + AppleDB 摄取 + 详情浏览  

### Phase 2 — 元数据增强 + 目录 UI ✅

- [x] ipsw.me 时间 / signed 抽样 + GDMF `isCurrent`  
- [x] 列表 + **竖向**时间线（**现定位为目录模式**，非终局路线图）  

### Phase 3 — 系列泳道路线图 MVP ✅

- [x] `seriesMajor` / `seriesKey` 解析与入库  
- [x] `RoadmapSeriesBuilder`（单系列 nodes + 同泳道顺序边 + 布局）  
- [x] 系列选择器（侧栏，按 major 倒序）  
- [x] `SeriesRoadmapView` 横向四泳道  
- [x] 点选 → 详情；列表/目录时间线保留  
- [x] `xcodebuild` 通过（见 `docs/P3-REPORT.md`）

### Phase 4 — 关系边 + 公测泳道 + 体验

- [ ] 跨泳道 branch 边  
- [ ] Public Beta 启发式 → 独立公测泳道  
- [ ] 时间刻度 / 滚到当前可用  
- [ ] macOS 系列图；轻量动效  

### Phase 5 — 产品化（按需）

- [ ] 增量刷新  
- [ ] 更多平台系列  
- [ ] 导出 / 新版本通知  

---

## 8. 成功标准

### 数据与目录（已基本满足）

1. iOS + macOS 目录可浏览；正式版日期可增强到秒级  
2. 详情：版本 / build / 大小 / IPSW 外链 / 签名 / notes  
3. Beta·RC·BSI 可区分；无二进制托管；断网可读缓存  

### 路线图（P3 起）

4. **按系列分图**（如 18 / 26 / 27），用户明确知道在看哪一代  
5. 单图内通道泳道 + 时间顺序可读，节点不糊成一团  
6. 点节点仍落到同一套详情与外链

---

## 9. 风险与缓解

| 风险 | 影响 | 缓解 |
|------|------|------|
| AppleDB / ipsw.me 变更或停服 | 数据中断 | 本地快照；GDMF 降级仅「当前正式+BSI」 |
| Public/Dev Beta 难分 | 通道标签不准 | 启发式 + UI 免责 |
| BSI 包结构复杂（OTA / `.aea`） | 下载体验差 | BSI 以元数据+官方说明为主，不强行当 IPSW |
| 限流 | 拉取失败 | 缓存、ETag、backoff、禁止全表扫 |
| App Store 审核 | 被拒 | 明确非官方；外链下载；或先做 Web/侧载 macOS |
| 法律误解「可下 Beta = 可分发」 | 合规风险 | 产品边界写死：只链 CDN |

---

## 10. 参考项目与文档

| 资源 | 用途 |
|------|------|
| [littlebyteorg/appledb](https://github.com/littlebyteorg/appledb) | 数据模型事实来源 |
| [blacktop/ipsw](https://github.com/blacktop/ipsw) | 多源固件工具参考 |
| [petarov/query-apple-firmware-updates](https://github.com/petarov/query-apple-firmware-updates) | ipsw.me + SQLite 缓存模式 |
| ipsw.me API | https://ipsw.me/api/ |
| AppleDB API.md | 仓库内 API 文档 |
| GDMF | `https://gdmf.apple.com/v2/pmv` |
| BSI 支持文 | https://support.apple.com/en-us/102657 |

---

## 11. 已确认 / 仍开放

| 决策 | 状态 |
|------|------|
| 首发形态 | ✅ **macOS SwiftUI 原生**（Xcode 工程已建） |
| 产品重心 | ✅ **信息展示**（时间线 + 元数据；下载仅外链） |
| 首发 OS 范围 | 建议 MVP **iOS + macOS**（schema 预留其他）— 待最终点头 |
| 登录/云同步 | 建议 v1 **纯本地** |
| Public Beta 独立轨道 | 建议 v1 启发式，不阻塞 |
| 技术栈 | ✅ SwiftUI + SwiftData + URLSession 摄取 |

---

## 12. 下一步（确认计划后）

1. 主人确认第 11 节决策  
2. Phase 0：写探活脚本与 `api-contract.md`  
3. Phase 1：落库 + ingest MVP  
4. Phase 2：时间轴 UI 原型  

---

*本计划基于 2026-07-23 对 AppleDB、ipsw.me、GDMF、Developer RSS 的文档与实测交叉验证。接口细节可能随上游变更；实现前以 Phase 0 探活结果为准。*
