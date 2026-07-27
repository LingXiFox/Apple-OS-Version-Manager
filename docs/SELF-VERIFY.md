# Self-verification log (2026-07-23)

## Bugs found & fixed (why it felt “completely broken”)

1. **`laidOutSeries` returned `nil` when cache miss**  
   After the “performance” change, the UI only showed a layout if it was already in `layoutCache`. First paint / race → blank roadmap.  
   **Fix:** always fall back to `buildLayout`; rebuild active series synchronously.

2. **Three-column empty detail**  
   Permanent third column wasted space.  
   **Fix:** two-column `NavigationSplitView`; detail only as floating panel when a node is selected.

3. **Main-thread layout thrash**  
   Rebuilding many series on every catalog change froze clicks.  
   **Fix:** build active series only on critical path; warm others in a utility `Task`.

4. **Public beta empty**  
   Live Developer RSS currently has **0** Public Beta items (only Dev betas).  
   **Fix:** seed `Resources/public_beta_builds.json` + RSS merge; virtual public-lane nodes.

5. **SDK/Simulator noise**  
   Default hide; toggle in sidebar.

## Automated checks

```bash
./scripts/run_tests.sh               # compiles production sources + assertions
xcodebuild … build                   # BUILD SUCCEEDED
```

## Runtime checks (this machine)

| Check | Result |
|-------|--------|
| Launch Debug `.app` | Process stays up, no stderr |
| Window title iOS 27 | `4 节点 · 公测 0 · 缓存 5 图` |
| Window title iOS 26 (after select / seed) | `84 节点 · 公测 17 · 缓存 5 图` |
| SQLite store | 4658 releases; iOS/26 ≈ 67 device nodes without SDK |
| Graph SQL sim | ~64 sequential + ~28 branch edges for iOS/26 |
| Screenshot | `/tmp/aos-verify3.png` — four lanes + public + dashed cross edges |

## How to re-verify

1. Xcode Run (or open DerivedData Debug `.app`)
2. Confirm series list + roadmap canvas
3. Click a node → floating detail appears; close with ×
4. Switch series → should stay responsive (cache)
5. Zoom slider works; scroll pans
6. Optional: full **刷新目录** to refresh GDMF/ipsw.me/RSS
