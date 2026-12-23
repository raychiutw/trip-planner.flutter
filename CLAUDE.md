# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 專案性質

[trip-planner React SPA](https://github.com/raychiutw/trip-planner) 的 iOS/Android 移植版(Flutter)。**後端不動**:共用同一套後端 API(預設新 api `https://trip-planner-api-production.lean-lean.workers.dev`;舊 Pages Functions 入口已退役),本 repo 只是另一個 client — 多數設計決策由此約束推導。P0~P2 移植範圍(唯讀畫面 → CRUD → 離線/AI)皆已完成,後續待辦一律在 GitHub Issues。

## 常用指令

```bash
flutter pub get
flutter test                                          # 全部測試
flutter test test/api/api_client_test.dart            # 單檔
flutter test --plain-name "429"                       # 依測試名過濾
flutter analyze                                       # 完成定義:零 error/warning
flutter run                                           # 連 prod API；一律使用測試帳號（flavor 預設 production）
flutter run --flavor beta $(sh tool/app_environment.sh beta-defines | sed 's/^/--dart-define=/')   # 連 stage 的 Beta（bundle id com.raychiu.tripline.beta）
sh tool/tests/workflow-guard-test.sh                  # 發版 workflow 守門的 mutation 測試（改 .github/workflows 後跑）
```

## 開發流程(強制)

- **一律走 Matt Pocock engineering skill 工作流**:
  - 主線:`/grill-with-docs`(訪談收斂,同時產出 `GLOSSARY.md` 詞彙與 `docs/adr/`)→ `/to-spec`(合成 spec 並發成 GitHub Issue,貼 `ready-for-agent`)→ `/to-tickets`(拆成 tracer-bullet 票)→ `/implement`(內部驅動 `/tdd` 一次一個紅綠切片,收尾跑 `/code-review`)。
  - 單一 fresh context 做得完、沒有 blocker、沒有需要另行發布的產品決策，且無有意義垂直切片的小功能，可在 `/grill-with-docs` 確認範圍與測試 seam 後略過 `/to-spec`、`/to-tickets`，直接進入 `/implement`。
  - **步驟 1~3 要在同一個 context window 內完成**,不要中途 compact;接近上限就 `/handoff` 換新 session。每個 `/implement` 開新 context。
  - 分流:bug 用 `/diagnosing-bugs`;外部進來的 issue 用 `/triage`(自己 `/to-tickets` 產的票不要 triage);設計問題需要跑起來才答得出來時用 `/prototype`;範圍大到一個 session 裝不下的用 `/wayfinder`。
  - 忘記該用哪個 skill 就問 `/ask-matt`。
- **寫 `lib/` 的程式碼前先讀 `CODING_STANDARDS.md`** 中相關的節(九節,附行號):它是編碼規範的唯一出處,也是 `/code-review` Standards 軸的主要依據,規則有異動改那裡,本檔只留摘要、衝突時以它為準。UI／UX 在 `DESIGN.md`,詞彙在 `GLOSSARY.md`,難逆轉的決策在 `docs/adr/`,貢獻流程在 `CONTRIBUTING.md`。
- **TDD 紅綠重構**:任何 production code 變更先寫失敗測試。修 bug 先寫重現測試。
- **完成定義**:`flutter analyze` 零 error/warning + `flutter test` 全綠。
- **不直接 commit 到 `master`**:開 feature branch → `/ship` 開 PR。base branch 是 `master`(無 `main`)。
- 文件、註解、commit message 一律繁體中文(台灣用語),技術名詞保留英文。

## 發版與 Beta／正式分流（ADR-0021）

- **版號規則**：見 `AGENTS.md`「版號規則」，發版要改的檔案見 `docs/versioning.md`。
- **兩顆 App**：正式 `com.raychiu.tripline`（Tripline），Beta `com.raychiu.tripline.beta`（Tripline Beta，連 stage、永不送審）。iOS／Android 都用 flavor（`production`／`beta`，預設 production）；Beta 身分只在 `ios/Flutter/Identity-beta.xcconfig`、`android/app/build.gradle.kts` 的 `beta` flavor 與 `tool/app_environment.sh beta-defines`（stage 網址只寫在這支）三處定義，程式碼不寫死。Dart 端只經 `lib/app/app_environment.dart` 讀環境。
- **workflow**：`mobile.yml` 只做 CI（`ci`、`release-guards`）；`mobile-beta.yml` 合併進 master 自動出 Beta（TestFlight／Play internal，文件類變更〔`**/*.md`、`docs/**`〕不觸發）；`mobile-production.yml` 只有 `workflow_dispatch`、只能在 master、經 `mobile-release` 審核人；Android 上傳 Play internal 後，同一個 build 推到封閉測試（`alpha`，外部測試人員）。**沒有 stage 手動部署入口、沒有自動發正式版。**
- **build 號**：公式只在 `tool/next-build-number.rb`：新號 = max(App Store Connect 這顆 App 的最大 build 號, Play 這個 package 所有軌道與已上傳 bundle 的最大 versionCode, 起點 − 1) + 1，起點正式 80,000、Beta 1（承接舊算式在商店留下的最大號約 78,6xx，不必手動確認商店現況）。workflow 的 `build-number` job 用既有的 App Store Connect API key 與 Play 服務帳戶唯讀查詢、只算一次，iOS 與 Android 兩個 job 用同一個號（`needs` 它），所以號碼只在真的上傳時才增長、兩個商店同號；Re-run 沿用同一次 run 存下的號碼。任一邊查詢失敗或回應看不懂就整個 run 失敗、不上傳，沒有任何退路（不退回 run number 或猜值），上限 2,100,000,000；workflow 不得自行計算（守門檢查）。**版本號只增不減（#691，2026-12-20 owner 決定，同 purrdr）**：Beta 是 max(tag 算法, `VERSION`)（`tool/beta-version.sh`）；**測過的 Beta 版號就是正式版號**，只是不帶 beta 字樣，build 號兩顆 App 各自計算。`tool/production-preflight.sh` 要求 `VERSION` 等於這個 commit 的 Beta 版號（`VERSION` 落後 Beta 序列就擋下並提示要設多大）、這個 commit 的 Beta 已成功上傳，另外 `VERSION` 須等於 pubspec x.y.z、CHANGELOG 有該版段落、大於最新 `v*` tag。發版 PR 把 `VERSION` 設成大於目前 Beta 的版本並寫 CHANGELOG → 合併後那個 commit 的 Beta 就是這一版 → 測過後觸發正式版 → 打 `v<版本>` tag，下一個 Beta 從 tag+1 起算。
- **簽章**：iOS 手動簽章（ADR-0021，2026-12-20 由雲端簽章改回）：匯入 Distribution 憑證 p12、`tool/download-profile.rb` 下載既有 App Store 描述檔（正式「Tripline App Store CI」、Beta「Tripline Beta App Store CI」，名稱與 `ios/ExportOptions.plist` 一致）；archive 不簽章、ad-hoc 簽 entitlements 後 `exportArchive`；匯出與上傳逾時自動重試，archive／aab 存成 artifact 讓 Re-run 沿用。
- **守門**：`tool/check-{ci,beta,production}-workflow.sh`（共用的 `tool/workflow-guards.rb` 移植自 purrdr.ios，加本 repo 專屬的 `tool/workflow_guard.rb`）以 YAML 語法樹檢查：不容錯（無 `continue-on-error`、`||`、`set +e`）、checkout 無 `ref`、機密只在步驟層 env、concurrency；`tool/scan-artifact-for-stage.sh` 掃正式 artifact 不含 stage 網址與 Beta 識別。改 workflow 要先過 `release-guards`。

## 架構

分層單向依賴(上層用下層):`features/` → `ui/` → `app/` → `api/` → `models/` → `theme/`。`models/` 是純 Dart(不 import Flutter),`theme/` 不依賴任何人。分層規範與兩個既有例外見 `CODING_STANDARDS.md`「分層與依賴方向」。

### Provider 鏈(riverpod 3.x)

`bearerTokenSourceProvider` → `apiClientProvider` → `authRepositoryProvider`／`accountRepositoryProvider`／`tripRepositoryProvider`；`authRepositoryProvider` 與 `accountRepositoryProvider` 供 `authStateProvider`（全 app 認證 SoT）使用，後者再驅動 `appRouterProvider`。測試 override 鏈上任一節點即可替換下游。行程詳情的 trip/days/notes 使用 `StreamProvider.family<_, String>`（`lib/features/trip_detail/trip_providers.dart:16,32,49`）；segments 同型，entry 使用 `(tripId, entryId)` 作為 key。timeline/map/notes 三畫面 watch 同一 family 實例共用 fetch（對應 web 版 TripLayout），SWR 先 emit 本機快取再 emit 網路。

注意:flutter_riverpod 3.x 未匯出 `Override` 型別,測試的 overrides 直接以 list literal 傳入 `ProviderScope`。

### 認證(關鍵且非顯而易見)

認證只走 OAuth PKCE 與 Bearer(ADR-0014,取代 ADR-0005 的 cookie 路線):

- 登入是系統瀏覽器授權(`OAuthLoginService`),以 https callback(Universal Link／App Link)回到 app;**App 內沒有密碼表單,也不保管密碼**。callback 網域、client id、API origin 都是 `--dart-define`／gradle 設定值,不得寫死
- access token 只放記憶體(15 分鐘);refresh token 每次使用即輪替,落地在 Keychain／Keystore(`SecureOAuthTokenStore`),保護等級 `passcode`(預設)或 `biometric`(生物辨識登入:只接受生物辨識;開關開啟時驗一次,關閉改回一般保存)。裝置沒設密碼時不落地。開啟生物辨識登入者登出時**保留**憑證與金鑰、不撤銷(留「登出後密封」標記(`sealedAfterLogout`),冷啟動不讀受保護憑證、停在歡迎頁,按「登入」才跳生物辨識解鎖並 refresh;標記與 0.42.0 啟動遷移刪的舊版保留標記不同鍵);未開啟者與切換帳號登出撤銷並清除(ADR-0020,部分取代 ADR-0019)
- `ApiClient` 統一帶 `Authorization`(token 綁定金鑰時是 `DPoP` 加每請求重簽的 proof,否則 `Bearer`;ADR-0015);**不送 Cookie／Origin**。不要繞過它用 raw dio 打 API
- DPoP 金鑰每次登入產生一把(硬體優先:iOS Secure Enclave／Android Keystore,沒有才退軟體金鑰),與登入憑證同生同滅(開啟生物辨識登入者登出時一起保留;其餘登出、refresh 被拒、帳號刪除都一起刪除;開關生物辨識登入只改憑證保護等級,金鑰不動;ADR-0019／ADR-0020);介面是 `ProofKey`(`lib/api/dpop/`)。SSE 帶同樣的標頭並處理 `event: reconnect`
- refresh 被後端拒絕(400／401)會清憑證並由 `bearerTokenSource.signedOut` 通知 `authStateProvider` 回到未登入
- `authStateProvider` 的身分優先取 id_token claims(驗過 `exp`／`aud`),否則落回 `currentUser()`(401 回 null 不 throw);登入後跳轉靠 router redirect(`refreshListenable` 橋接 authState 變化),歡迎頁（`WelcomeRoute`，唯一登入入口）自己不導航
- **API origin 預設是新 api**(`kTriplineOrigin`;網頁版網域 `kTriplineWebOrigin` 另外,分享連結、隱私頁用它)。新認證連不上已退役的舊入口(見 ADR-0014),若要指向其他後端須同時換掉認證,不是只改 `TRIPLINE_API_ORIGIN`

## 測試慣例

三層鏡像 `lib/`:models(純 fromJson + edge case)、api(`http_mock_adapter` + `InMemoryOAuthTokenStore`,不碰 `SecureOAuthTokenStore` 的真平台通道)、screens(widget test + `ProviderScope` override,mocktail mock repository,假 GoRouter 當導航探針)。具體手法、provider override 與假綠燈防呆見 `CODING_STANDARDS.md`「測試規範」「測試不可假綠」。

## Agent skills

### Issue tracker

Issues 與 PRD 使用 GitHub Issues（`raychiutw/trip-planner.flutter`），透過 `gh` CLI 操作。詳見 `docs/agents/issue-tracker.md`。

### Triage labels

使用預設五種 triage labels：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。詳見 `docs/agents/triage-labels.md`。

### Domain docs

採 single-context 架構。根目錄 `GLOSSARY.md` 是**詞彙表**(只定義語彙,不寫實作細節),由 `/grill-with-docs` 驅動的 `/domain-modeling` 隨討論即時更新;`docs/adr/` 按需建立,只有「難以逆轉 + 沒 context 會困惑 + 真實 trade-off」三者皆備才開。詳見 `docs/agents/domain.md`。
