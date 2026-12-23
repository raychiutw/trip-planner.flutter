# AGENTS.md

本檔是 Codex 與其他 coding agent 在此 repository 的工作契約。

本檔依使用者明確要求與 `CLAUDE.md` 並存。兩者各自維護，沒有自動同步機制；改到共同規則時記得兩邊都改。若內容衝突，不得自行挑選，先向使用者指出差異。

## 開工前檢查

1. 先讀本檔，再讀任務明確點名或依工作流需要使用的每一份 `SKILL.md`；必要 skill 不可用時必須停下並回報，不得跳過，也不得以手動步驟冒充已執行 skill。
2. 讀取 `GLOSSARY.md` 與工作範圍相關的 `docs/adr/`，沿用既有領域詞彙與決策。
3. **要寫或改 `lib/` 的程式碼前，先讀 [`CODING_STANDARDS.md`](CODING_STANDARDS.md) 中與工作範圍相關的節**。那份是本 repo 編碼規範的唯一出處，也是 `code-review` Standards 軸的主要依據；本檔只留摘要，兩者衝突時以該份為準。UI／UX 另讀 `DESIGN.md`。
4. 先確認目前 branch、worktree 與既有變更；不得覆蓋或順手提交不屬於本次任務的內容。
5. 程式碼探索優先使用下列 Codebase Knowledge Graph；不足時才退回文字或檔案搜尋。

<!-- codebase-memory-mcp:start -->
# Codebase Knowledge Graph (codebase-memory-mcp)

This project uses codebase-memory-mcp to maintain a knowledge graph of the codebase.
ALWAYS prefer MCP graph tools over grep/glob/file-search for code discovery.

## Priority Order
1. `search_graph` — find functions, classes, routes, variables by pattern
2. `trace_path` — trace who calls a function or what it calls
3. `get_code_snippet` — read specific function/class source code
4. `query_graph` — run Cypher queries for complex patterns
5. `get_architecture` — high-level project summary

## When to fall back to grep/glob
- Searching for string literals, error messages, config values
- Searching non-code files (Dockerfiles, shell scripts, configs)
- When MCP tools return insufficient results

## Examples
- Find a class: `search_graph(name_pattern=".*TripRepository.*")`
- Who calls it: `trace_path(function_name="ApiClient", direction="inbound")`
- Read source: `get_code_snippet(qualified_name="lib.api.api_client.ApiClient")`
<!-- codebase-memory-mcp:end -->

## 專案性質

本 repo 是 [trip-planner React SPA](https://github.com/raychiutw/trip-planner) 的 iOS／Android Flutter 移植版。**後端不動**：共用同一套後端 API（預設新 api `https://trip-planner-api-production.lean-lean.workers.dev`；舊 Pages Functions 入口已退役），此 repo 只是另一個 client。P0（唯讀畫面）、P1（收藏／停留點 CRUD／AI 聊天／共編）與 P2（分享匯入、設定、OAuth PKCE Bearer 認證、離線快取）皆已完成，現在是既有功能的維護與增修。

## 強制開發流程

凡新增、移除或改變產品行為，或修改 production code，必須使用 Matt Pocock engineering skills，並依下列主線執行：

`grill-with-docs → to-spec → to-tickets → implement → code-review`

本節即為使用者對這條 repo 工作流的預先指定；不必等使用者逐一重打 slash command，但每個 skill 規定的停點、確認與外部發布步驟仍必須照做。

- `grill-with-docs`：在寫 code 前逐題收斂共同理解；一次只問一題。能由 repository 回答的事自行查證，不問使用者。即時維護 `GLOSSARY.md` 詞彙；ADR 只在「難以逆轉、缺少脈絡會困惑、存在真實 trade-off」三者都成立時建立。
- `to-spec`：預設不可省略。沿用已完成的討論，不重新訪談；探索現況、提出最少且最高層的既有測試 seam，取得使用者確認後，將 spec 發布到 GitHub Issues 並加上 `ready-for-agent`。**只有單一 fresh context 做得完、沒有 blocker、沒有需要另行發布的產品決策，且不具備有意義垂直切片的小功能，才可略過 `to-spec`**；略過時仍須先由 `grill-with-docs` 確認範圍與測試 seam，再直接進入 `implement`。
- `to-tickets`：將工作拆成可獨立驗證、可在單一 fresh context 完成的 tracer-bullet 垂直切片，標示 blocking edges，取得使用者同意後發布。**只有整個變更確定可在單一 fresh context 完成、沒有 blocker，且無有意義的垂直切片可拆時才可省略**；省略後由已確認的 spec，或符合上一條例外的共同理解，直接進入 `implement`。
- `implement`：**一律不可省略，也不得以直接手動編輯取代**。從已核准的 spec、tickets，或符合上述小功能例外的已確認範圍開始，每個 `implement` 使用 fresh context；在已確認的 seam 以 `tdd` 一次完成一個 red → green 垂直切片，定期跑單檔測試與 type check，結尾跑完整測試，再依 `code-review` 對 Standards／Spec 兩軸審查，最後才提交目前 feature branch。
- `code-review` 是 `implement` 的完成 gate，不是可選的事後補件；必須能追溯到原始 spec／Issue，或小功能例外的已確認範圍，並使用明確 fixed point。

流程分流仍不得繞過 `implement`；除上述小功能例外外，也不得繞過 `to-spec`：bug 先用 `diagnosing-bugs` 找 root cause 與重現方式；外部 issue 先用 `triage`（自己由 `to-tickets` 建立的票不 triage）；需要跑起來才能回答的設計問題用 `prototype`；大到一個 session 裝不下的工作先用 `wayfinder`；不確定流程時用 `ask-matt`。

`grill-with-docs`、需要的 `to-spec` 與 `to-tickets` 應在同一 context window 完成，不得中途 compact；接近上限時用 `handoff` 換新 session。每個 `implement` 另開 fresh context。

純唯讀回答、狀態查核，以及只維護 agent 指令本身，不需要為此建立產品 spec；但使用者明確點名的 skill 仍必須完整執行。

## Git 與完成定義

- 不直接 commit 到 `master`；使用 feature branch，最後透過 `ship` 開 PR。base branch 是 `master`，不是 `main`。
- 有既有 worktree 變更時只刻意 stage 本次檔案，不使用會收進無關變更的廣泛 staging。
- production code 變更必須先有失敗測試；bug fix 先有重現測試。測試驗證公開行為，不耦合內部實作。
- 完成定義：`flutter analyze` 零 error／warning，且 `flutter test` 全綠。
- 文件、註解與 commit message 一律使用繁體中文（台灣用語）；技術名詞保留英文。

## 常用指令

```bash
flutter pub get
flutter test                                          # 全部測試
flutter test test/api/api_client_test.dart            # 單檔
flutter test --plain-name "429"                       # 依測試名稱過濾
flutter analyze                                       # 完成定義：零 error／warning
flutter run                                           # 連 prod API；一律使用測試帳號（flavor 預設 production）
flutter run --flavor beta $(sh tool/app_environment.sh beta-defines | sed 's/^/--dart-define=/')   # 連 stage 的 Beta（bundle id com.raychiu.tripline.beta）
sh tool/tests/workflow-guard-test.sh                  # 發版 workflow 守門的 mutation 測試（改 .github/workflows 後跑）
```

## 版號規則

格式是 `主版.次版.修訂`（`x.y.z`）。Tripline 四個 repo（Web、API、App、Agent）各自獨立編號，不必相同。

| 遞增 | 什麼時候 |
|---|---|
| 主版 `x` | 舊版不能再用，或產品大改版。由擁有者決定 |
| 次版 `y` | 新功能，或使用者明顯感覺得到的改變；修訂歸零 |
| 修訂 `z` | 修正問題、小幅調整 |

- 一版有多項改動時，取最高的一級。
- 版號只增不減，發過的不重用。
- 只改文件或 CI、使用者不受影響時，不遞增版號。
- 功能 PR 不改版號；發版 PR 集中改版號與 CHANGELOG。只有一個 PR 的版本可以直接在那個 PR 改。
- `CHANGELOG.md` 寫使用者看得懂的變更並附票號。
- 發版要改的檔案與 Beta／正式版號的關係：`docs/versioning.md`。改規則時兩邊一起改。

## 發版與 Beta／正式分流（ADR-0021）

- **兩顆 App**：正式 `com.raychiu.tripline`（Tripline），Beta `com.raychiu.tripline.beta`（Tripline Beta，連 stage、永不送審）。iOS／Android 都用 flavor（`production`／`beta`，預設 production）；Beta 身分只在 `ios/Flutter/Identity-beta.xcconfig`、`android/app/build.gradle.kts` 的 `beta` flavor 與 `tool/app_environment.sh beta-defines`（stage 網址只寫在這支）三處定義，程式碼不寫死。Dart 端只經 `lib/app/app_environment.dart` 讀環境。
- **workflow**：`mobile.yml` 只做 CI（`ci`、`release-guards`）；`mobile-beta.yml` 合併進 master 自動出 Beta（TestFlight／Play internal，文件類變更〔`**/*.md`、`docs/**`〕不觸發）；`mobile-production.yml` 只有 `workflow_dispatch`、只能在 master、經 `mobile-release` 審核人；Android 上傳 Play internal 後，同一個 build 推到封閉測試（`alpha`，外部測試人員）。**沒有 stage 手動部署入口、沒有自動發正式版。**
- **build 號**：公式只在 `tool/next-build-number.rb`：新號 = max(App Store Connect 這顆 App 的最大 build 號, Play 這個 package 所有軌道與已上傳 bundle 的最大 versionCode, 起點 − 1) + 1，起點正式 80,000、Beta 1（承接舊算式在商店留下的最大號約 78,6xx，不必手動確認商店現況）。workflow 的 `build-number` job 用既有的 App Store Connect API key 與 Play 服務帳戶唯讀查詢、只算一次，iOS 與 Android 兩個 job 用同一個號（`needs` 它），所以號碼只在真的上傳時才增長、兩個商店同號；Re-run 沿用同一次 run 存下的號碼。任一邊查詢失敗或回應看不懂就整個 run 失敗、不上傳，沒有任何退路（不退回 run number 或猜值），上限 2,100,000,000；workflow 不得自行計算（守門檢查）。**版本號只增不減（#691，2026-12-20 owner 決定，同 purrdr）**：Beta 是 max(tag 算法, `VERSION`)（`tool/beta-version.sh`）；**測過的 Beta 版號就是正式版號**，只是不帶 beta 字樣，build 號兩顆 App 各自計算。`tool/production-preflight.sh` 要求 `VERSION` 等於這個 commit 的 Beta 版號（`VERSION` 落後 Beta 序列就擋下並提示要設多大）、這個 commit 的 Beta 已成功上傳，另外 `VERSION` 須等於 pubspec x.y.z、CHANGELOG 有該版段落、大於最新 `v*` tag。發版 PR 把 `VERSION` 設成大於目前 Beta 的版本並寫 CHANGELOG → 合併後那個 commit 的 Beta 就是這一版 → 測過後觸發正式版 → 打 `v<版本>` tag，下一個 Beta 從 tag+1 起算。
- **簽章**：iOS 手動簽章（ADR-0021，2026-12-20 由雲端簽章改回）：匯入 Distribution 憑證 p12、`tool/download-profile.rb` 下載既有 App Store 描述檔（正式「Tripline App Store CI」、Beta「Tripline Beta App Store CI」，名稱與 `ios/ExportOptions.plist` 一致）；archive 不簽章、ad-hoc 簽 entitlements 後 `exportArchive`；匯出與上傳逾時自動重試，archive／aab 存成 artifact 讓 Re-run 沿用。
- **守門**：`tool/check-{ci,beta,production}-workflow.sh`（共用的 `tool/workflow-guards.rb` 移植自 purrdr.ios，加本 repo 專屬的 `tool/workflow_guard.rb`）以 YAML 語法樹檢查：不容錯（無 `continue-on-error`、`||`、`set +e`）、checkout 無 `ref`、機密只在步驟層 env、concurrency；`tool/scan-artifact-for-stage.sh` 掃正式 artifact 不含 stage 網址與 Beta 識別。改 workflow 要先過 `release-guards`。

## 架構

分層單向依賴（上層使用下層）：`features/` → `ui/` → `app/` → `api/` → `models/` → `theme/`。`models/` 是純 Dart，不 import Flutter；`theme/` 不依賴其他層。完整規則與既有例外見 `CODING_STANDARDS.md`「分層與依賴方向」一節。

### Provider 鏈（Riverpod 3.x）

`bearerTokenSourceProvider` → `apiClientProvider` → `authRepositoryProvider`／`accountRepositoryProvider`／`tripRepositoryProvider`；`authRepositoryProvider` 與 `accountRepositoryProvider` 供 `authStateProvider`（全 app 認證 SoT）使用，後者再驅動 `appRouterProvider`。測試可 override 鏈上任一節點以替換下游。

行程詳情的 trip／days／notes／entry／segments 使用 `StreamProvider.family`（`lib/features/trip_detail/trip_providers.dart:16,32,49,57,125`），不是 `FutureProvider.family` —— StreamProvider 才能做 SWR 兩段式發射（先 emit 本機快取 stale，再 emit 網路 fresh）。timeline／map／notes 三個畫面 watch 同一 family 實例共用 fetch，對應 web 版 TripLayout。

Flutter Riverpod 3.x 未匯出 `Override` 型別；測試 overrides 直接用 list literal 傳入 `ProviderScope`。

### 認證與 API 安全規則

認證只走 OAuth PKCE 與 Bearer（ADR-0014，取代 ADR-0005 的 cookie 路線），repository 與畫面層都不得自己拼認證 header：

- 登入是系統瀏覽器授權，以 https callback（Universal Link／App Link）回到 app；App 內沒有密碼表單，也不保管密碼。callback 網域、client id、API origin 都是建置時設定值（`--dart-define`／gradle），不得寫死。
- access token 只放記憶體（15 分鐘）；refresh token 每次使用即輪替，落地於 Keychain／Keystore，保護等級 `passcode`（預設）或 `biometric`；裝置沒設密碼時不落地。
- `ApiClient` 統一帶 `Authorization`：token 綁定金鑰時是 `DPoP <token>` 加每請求重簽的 proof，否則 `Bearer <token>`（ADR-0015）；**不送 `Cookie`、不送 `Origin`**，不得繞過它用 raw Dio 呼叫 API。DPoP 金鑰每次登入產生、隨登入憑證刪除，硬體優先、退軟體；SSE 同樣帶標頭並處理 `event: reconnect`。
- refresh 被後端拒絕（400／401）會清憑證，並經 `bearerTokenSource.signedOut` 讓 `authStateProvider` 回到未登入。
- `currentUser()` 收到 401 時回傳 `null`，不 throw。登入後跳轉靠 router redirect；歡迎頁（`WelcomeRoute`）本身不導航。
- 預設 API origin 已是新 api；舊入口已退役，新認證連不上它，指向其他後端須同時換掉認證，不是只改 `TRIPLINE_API_ORIGIN`。

### ApiClient 行為規則

每條規則都有對應測試，改動時必須同步測試：

1. 非 2xx → throw `ApiError`（三層 fallback 解析見 `api_error.dart`）。
2. 一般請求與 SSE 串流共用 `retry_policy.dart` 的純決策，靠 `isRetryAttempt` 限制**最多重送一次**：①**429** 僅 `GET`／`HEAD`，讀 `Retry-After` 等待後重送（clamp 0–30 秒，缺漏回 1 秒）；②**edge block page**（2xx 非 204 但 `Content-Type` 含 `text/html` 的 CDN 攔截頁）重試條件與 429 相同，重送後仍是攔截頁則丟 `SYS_UPSTREAM_UNAVAILABLE`；③**Bearer 401** 且 `_bearerSource.refresh()` 回 true 才重送，**不分 method**（`POST`／`PATCH`／`DELETE` 一樣重送）。`ApiClient` 統一轉換 429 與攔截頁錯誤，並保留 `Retry-After`。「mutation 絕不 retry」是錯的說法，只有 429／edge block 不重送 mutation。
3. 204／空 body → `null`。
4. 路徑參數使用 `Uri.encodeComponent`。

### Model 解析規則

Wire 格式是 camelCase（server `deepCamel()`）；數字使用 `(json['x'] as num?)?.toInt()`／`.toDouble()`；bool flag 接受 0／1 與 bool：`json['x'] == 1 || json['x'] == true`；日期時間保留字串，不轉 `DateTime`；缺少 list → `[]`；缺少 `sortOrder`／`version` → `0`。完整規則、欄位行號與後端契約細節見 `CODING_STANDARDS.md`「Model 與 fromJson 解析規則」與「API 層規範／後端契約細節」兩節；個別欄位仍以程式碼為準。

### Theme 取色規則

Widget 一律透過 `Theme.of(context).colorScheme` 取色。柔褐 tint 是唯一品牌強調色，內容 surface 跟隨 iOS 系統語意層級。`TpSystemColorsLight`／`TpSystemColorsDark` 只供 `AppTheme` 工廠建立 Light／Dark／High Contrast 主題，feature 不得直接引用；地圖逐日 pin／route palette 是唯一 rainbow 色例外。禁止 gradient 裝飾與 emoji icon。

### OCC

Models 帶 `version` 欄位；後端 PATCH 要傳 `expectedVersion`，收到 409 `STALE_ENTRY` 時重抓 server 真相後再套用，離線佇列走三方 rebase。停留點 meta、筆記與交通段的編輯路徑都已在用；行程本身無 `version`（走 `PUT /trips/:id`，last-write-wins），另有字串型的 `entryPoisVersion` 管 POI 結構操作，兩套 OCC 不可混用。

## 測試慣例

測試三層鏡像 `lib/`：

- Models：純 `fromJson` 與 edge case。
- API：`http_mock_adapter` + `InMemoryOAuthTokenStore`，不碰 `SecureOAuthTokenStore` 的真平台通道。
- Screens：widget test + `ProviderScope` override、mocktail mock repository、假 `GoRouter` 作為導航探針。

具體手法（provider override、依測試目的控制 error 態自動重試、假綠燈防線）見 `CODING_STANDARDS.md`「測試規範」與「測試不可假綠」兩節。只在已與使用者確認的公開 seam 測試；一次寫一個 failing test，再補最少 production code 使其通過。

## Agent skills

### Issue tracker

Issues 與 PRD 使用 GitHub Issues（`raychiutw/trip-planner.flutter`），透過 `gh` CLI 操作。詳見 `docs/agents/issue-tracker.md`。

### Triage labels

使用五種 triage labels：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。詳見 `docs/agents/triage-labels.md`。

### Domain docs

採 single-context 架構。根目錄 `GLOSSARY.md` 只作詞彙表，不放實作細節或 spec；由 `grill-with-docs` 驅動的 `domain-modeling` 隨討論即時更新。`docs/adr/` 只按上述三重門檻建立。詳見 `docs/agents/domain.md`。

## Matt Pocock 官方依據

以下來源皆為 `mattpocock/skills` 官方 GitHub repository，於 2026-08-03 核對：

- [README：Codex 安裝、一次性 setup 與 skills 分類](https://github.com/mattpocock/skills/blob/main/README.md)
- [grill-with-docs：主流程與文件產出規則](https://github.com/mattpocock/skills/blob/main/docs/engineering/grill-with-docs.md)
- [to-spec：測試 seam 確認、發布 spec 與 ready-for-agent](https://github.com/mattpocock/skills/blob/main/skills/engineering/to-spec/SKILL.md)
- [to-tickets：tracer-bullet 垂直切片、blocking edges 與發布規則](https://github.com/mattpocock/skills/blob/main/skills/engineering/to-tickets/SKILL.md)
- [implement：TDD、type check、完整測試、code-review 與 commit](https://github.com/mattpocock/skills/blob/main/skills/engineering/implement/SKILL.md)
- [tdd：預先確認 seam 與逐一 red → green](https://github.com/mattpocock/skills/blob/main/skills/engineering/tdd/SKILL.md)
- [code-review：Standards／Spec 兩軸審查](https://github.com/mattpocock/skills/blob/main/skills/engineering/code-review/SKILL.md)
- [setup-matt-pocock-skills：AGENTS／CLAUDE 與 docs/agents 設定契約](https://github.com/mattpocock/skills/blob/main/skills/engineering/setup-matt-pocock-skills/SKILL.md)
