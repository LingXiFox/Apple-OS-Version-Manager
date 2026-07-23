# API Contract & Field Mapping (P0)

> 探活日期：2026-07-23  
> 脚本：`python3 scripts/p0/probe_sources.py`  
> Fixtures：`docs/fixtures/`  
> 产品侧重：**信息展示**（时间线 + 详情），下载仅深链 Apple CDN

---

## 1. 源角色（定稿）

| 角色 | Base | 用途 | 不用于 |
|------|------|------|--------|
| **主库** | `https://api.appledb.dev` | 全历史、通道、URL、体积、notes | 秒级时间、官方「当前可用」权威 |
| **辅源** | `https://api.ipsw.me/v4` | 正式版秒级时间、`signed`、`/releases`、RSS | Beta/RC/BSI |
| **官方当前态** | `https://gdmf.apple.com/v2/pmv` | 当前公开版本 + BSI 列表 | 历史、下载 URL |
| **Beta 发现** | Developer Releases RSS | 新 Beta/RC 标题触发增量 | IPSW 元数据 |

**请求约定**

- 一律带 `User-Agent`（AppleDB 部分 key 无 UA 会 **403**）
- 建议 UA：`AppleOSVersionManager/<version> (macOS; info-display)`
- 尊重 `Cache-Control` / `ETag` / `Last-Modified`（AppleDB 常见 `max-age=14400`）
- 自限：ipsw.me ≤ 1–2 rps；AppleDB 优先用 OS 切片全量 + 本地缓存

---

## 2. 通道枚举（应用内）

```text
enum ReleaseChannel: String {
  case release      // 正式版
  case beta         // Developer / 未细分 Beta
  case publicBeta   // 启发式（RSS 标题 / 版本字符串）
  case rc           // Release Candidate
  case rsr          // 历史 Rapid Security Response
  case bsi          // Background Security Improvements（后台安全改进）
  case internal     // 内部（默认不展示）
  case unknown
}
```

### 2.1 从 AppleDB 推导

| 条件（优先级从高到低） | channel |
|------------------------|---------|
| `bsi == true` 或 version 匹配 `\([a-z]\)$` 且源为小包 OTA | `.bsi` |
| `rsr == true` | `.rsr` |
| `rc == true` 或 `key`/`uniqueBuild` 含 `-RC` | `.rc` |
| `beta == true` | `.beta`（可再试 publicBeta 启发式） |
| 否则 | `.release` |

**注意**

- `beta` / `rc` / `bsi` 在 JSON 中可能为 `true`/`false`，也可能字段缺失（当作 `false`）
- RC 的 **API key** 为 `iOS;{build}-RC`，记录内 `build` 仍是裸 build（如 `23F77`），`uniqueBuild` 为 `23F77-RC`
- BSI 版本形如 `26.3.1 (a)`，`build` 如 `23D771330a`；**几乎只有 OTA**，常带 `decryptionKey`，体积约数十 MB，不是完整 IPSW

### 2.2 Public Beta

无稳定布尔字段。v1 策略：

1. 默认归入 `.beta`
2. 若 Developer RSS 标题含 `Public Beta` 且 build 可匹配 → 标 `.publicBeta`
3. UI 文案：通道为推断时脚注「以 Apple 公告为准」

---

## 3. 规范化领域模型（App / SwiftData 目标）

信息展示优先字段：

```text
FirmwareRelease
  id: String                 // "{osStr}|{uniqueBuild ?? build}|{channel}"
  os: OSPlatform             // iOS, iPadOS, macOS, ...
  version: String            // marketing, e.g. "26.5.2", "27.0 beta 4"
  build: String
  uniqueBuild: String?       // RC 等去重
  channel: ReleaseChannel
  releasedAt: Date?          // 合并后
  releaseNotesURL: URL?
  securityNotesURL: URL?
  isCurrent: Bool            // GDMF PublicAssetSets 命中
  signedDeviceCount: Int?    // 展示用，非全量列表默认
  assets: [FirmwareAsset]
  sources: [DataSourceTag]   // appledb, ipswme, gdmf

FirmwareAsset
  type: ipsw | ota | installassistant | other
  url: URL                   // Apple CDN only
  sizeBytes: Int64?
  deviceIdentifiers: [String]
  hasDecryptionKey: Bool     // BSI/OTA；UI 提示「系统后台更新包」
```

### 3.1 字段合并优先级

| 字段 | 优先级 |
|------|--------|
| `version` / `build` / channel flags | AppleDB |
| `releasedAt` | **ipsw.me `releasedate`（ISO 秒）** > AppleDB `released`（日） > GDMF `PostingDate`（日） |
| IPSW `url` + `size` | AppleDB `sources[type=ipsw]` ≈ ipsw.me（交叉校验） |
| `signed` | ipsw.me bool（按设备）∪ AppleDB `signed` 列表；短 TTL 刷新 |
| `isCurrent` / 当前 BSI | **仅 GDMF** |
| notes URLs | AppleDB |

**唯一键**

```text
primary_key = osStr + "|" + (uniqueBuild ?? build)
// 同一 build 的 RC 与 release 靠 uniqueBuild / channel 区分
```

---

## 4. 源字段字典

### 4.1 AppleDB — `GET /ios/{osStr};{buildOrUnique}.json`

探活样例：

| 样例 | key | 结果 |
|------|-----|------|
| 正式 | `iOS;22H31` | `18.7.1`，ipsw ~8.8GB，notes 齐全 |
| Beta | `iOS;24A5390f` | `27.0 beta 4`，`beta:true`，ipsw ~10.7GB |
| RC | `iOS;23F77-RC` | `26.5 RC 2`，`rc:true`，`uniqueBuild:23F77-RC` |
| BSI | `iOS;23D771330a` | `26.3.1 (a)`，`bsi:true`，仅 ota + decryptionKey |

| 字段 | 类型 | 展示 | 备注 |
|------|------|------|------|
| `osStr` | string | ✅ | 过滤平台（**勿信 index 前缀 alone**） |
| `version` | string | ✅ | 直接作标题 |
| `build` | string | ✅ | |
| `uniqueBuild` / `key` | string | 内部 | RC 去重 |
| `released` | `YYYY-MM-DD` | ✅ | 日粒度 |
| `beta` / `rc` / `rsr` / `bsi` | bool? | ✅ 通道 | 缺失=false |
| `signed` | `true` \| `[identifier]` \| `[]` | ✅ | `[]` 表示当前无签名设备；list 为设备白名单 |
| `sources[].type` | string | ✅ | `ipsw` / `ota` / … |
| `sources[].size` | int | ✅ | 字节；格式化 GiB |
| `sources[].links[].url` | string | ✅ 外链 | 仅展示/打开，不代理 |
| `sources[].links[].decryptionKey` | string? | ⚠️ | BSI；**默认不在 UI 明文展示密钥**，仅标记「需系统解密」 |
| `releaseNotes` / `securityNotes` | **string URL 或 `{url, active}` 对象** | ✅ | 解码须兼容两种形态；系统浏览器打开 |
| `deviceMap` | [string] | 详情 | 可折叠列表 |

**Index 坑（实测）**

- `GET /ios/iOS/index.json` 返回约 2300 keys，其中 **含 iPadOS 等非 `iOS;` 前缀**
- 入库必须以详情 JSON 的 `osStr` 为准，或改用 `/ios/{osType}/main.json.gz` 后过滤

**Cache**：`Access-Control-Allow-Origin: *`，`cache-control: max-age=14400`

### 4.2 ipsw.me v4

| Endpoint | 探活 |
|----------|------|
| `GET /ipsw/{version}` | `26.5.2` → 多设备列表，含 `url/filesize/releasedate/signed` |
| `GET /ipsw/{identifier}/{buildid}` | **依赖设备是否曾发布该 build**；错误设备 → 404 |
| `GET /ipsw/{id}/24A5390f`（Beta） | **404**（确认无 Beta） |
| `GET /releases` | ~517 天；每日 `releases[{name,date,count,type}]` |
| `GET /timeline.rss` | 正式版推送 |
| `GET /devices` | ~277 设备；`name,identifier,boards,...` |

| 字段 | 展示 |
|------|------|
| `version` / `buildid` | ✅ |
| `url` | ✅ 外链 |
| `filesize` | ✅ |
| `releasedate` | ✅ **首选时间**（如 `2026-06-29T17:41:23Z`） |
| `signed` | ✅ bool（单设备维度） |
| hashes | 详情高级区可选 |

### 4.3 GDMF — `GET https://gdmf.apple.com/v2/pmv`

**实现注意**：macOS 上部分 Python 运行时对 GDMF 证书链校验失败；**App 内用 `URLSession`（系统信任库）即可**。P0 脚本在 urllib 失败时回退 `curl`。

| 段 | 平台（实测） | 用途 |
|----|--------------|------|
| `PublicAssetSets` | iOS, macOS, visionOS | 当前公开可更新正式版 |
| `AssetSets` | iOS, macOS, visionOS | 更广集合（含 Watch 混在 iOS 键下） |
| `PublicBackgroundSecurityImprovements` | iOS, macOS | **BSI 官方列表** |

BSI 条目字段：

| 字段 | 例 |
|------|-----|
| `ProductVersion` | `26.3.1` |
| `ProductVersionExtra` | `(a)` |
| `Build` | `23D771330a` |
| `PrerequisiteBuild` | `23D8133` |
| `PostingDate` | `2026-03-17` |
| `SupportedDevices` | identifier 列表 |

**无**下载 URL / 体积。与 AppleDB 用 `Build` 对齐后补资产。

### 4.4 Developer RSS

- URL：`https://developer.apple.com/news/releases/rss/releases.rss`
- 标题例：`visionOS 27.0 beta 4 (24M5326g)`、`Xcode 27 beta 4 (27A5228h)`
- 解析：`^(?P<os>iOS|iPadOS|macOS|watchOS|tvOS|visionOS)\s+(?P<ver>.+?)\s+\((?P<build>[^)]+)\)`
- 用途：写入 `release_events`，再拉 AppleDB 补全

---

## 5. 信息展示映射（UI 直接消费）

| UI 元素 | 数据 |
|---------|------|
| 时间轴节点标题 | `version` |
| 副标题 | `build` · `channel` 本地化标签 |
| 时间 | `releasedAt`（优先秒级） |
| 包大小 | 首选 `ipsw` 的 `size`；BSI 显示 OTA 典型大小 +「后台更新」 |
| 下载 | 外链按钮 → `NSWorkspace.shared.open(url)` |
| 签名 | 徽章：Signed / Partially / Unsigned（由设备列表推导） |
| 当前 | GDMF 命中 → 「当前可用」徽章 |
| 安全改进 | channel==bsi → 独立视觉轨道 |
| 脚注 | 数据来源 AppleDB / ipsw.me / Apple |

**不做（信息展示范围）**

- 不代理下载、不保存 IPSW
- 不展示 BSI `decryptionKey` 明文
- 不实现刷机 / restore

---

## 6. 本地 API 草图（P1+，供 SwiftUI 绑定）

应用内可先 Swift actor，不必 HTTP：

```text
FirmwareRepository
  func timeline(os: OSPlatform?, channels: Set<ReleaseChannel>, range: DateInterval?) -> [TimelineEvent]
  func detail(id: FirmwareID) -> FirmwareRelease?
  func refresh(sources: SourceMask) async throws -> RefreshReport
```

若未来拆服务端，REST 对齐：

```text
GET /timeline?os=iOS&channel=beta,rc&from=&to=
GET /firmware/iOS/23F84
GET /devices
POST /refresh
```

---

## 7. 探活结论 Checklist

| # | 断言 | 结果 |
|---|------|------|
| 1 | AppleDB 正式版有 version/build/date/ipsw size/url/notes | ✅ |
| 2 | AppleDB Beta 有 `beta:true` + IPSW | ✅ |
| 3 | AppleDB RC 有 `rc:true` + `-RC` key | ✅（需 UA） |
| 4 | AppleDB BSI 有 `bsi:true`，OTA + 小体积 | ✅ |
| 5 | ipsw.me 正式版有秒级时间与 filesize | ✅ |
| 6 | ipsw.me Beta → 404 | ✅ |
| 7 | ipsw.me `/releases` + RSS 可用 | ✅ |
| 8 | GDMF 含 PublicAssetSets + BSI | ✅ |
| 9 | Dev RSS 含 OS beta 标题与 build | ✅ |
| 10 | 信息展示闭环无需托管二进制 | ✅ |

---

## 8. 风险备忘（实现时）

1. **AppleDB index 混杂平台** → 以 `osStr` 过滤  
2. **无 UA → 403** → 统一 `URLSession` 配置  
3. **signed 形态多变** → 归一为 `SignedStatus`  
4. **BSI ≠ IPSW** → UI 文案区分「完整还原包」vs「后台安全更新」  
5. **GDMF 无 watchOS/tvOS Public 分区** → 这两平台 `isCurrent` 可能长期 false  
6. **ipsw.me 按 identifier+build 查可能 404** → 优先 version 列表或 AppleDB sources  

---

*以 `scripts/p0/probe_sources.py` 重跑结果为准；上游变更时更新本文件与 fixtures。*
