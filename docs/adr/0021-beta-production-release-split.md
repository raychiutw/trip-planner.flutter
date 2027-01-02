---
status: accepted
---

# 發版拆成 Beta 自動與正式手動，build 號與守門集中管理

部分取代 [ADR-0002](0002-decouple-store-upload-from-evidence-gates.md) 的 build 號公式與 VERSION 自動觸發。

## 決定

- **兩顆 App**：Beta（`com.raychiu.tripline.beta`，連 stage、OAuth client `tripline-mobile-beta`（2026-12-20 由 `tripline-mobile-uat` 改名，回跳 `/mobile/beta/oauth/callback`；trip-planner-api#153）、永不送審）與正式。以 iOS／Android flavor 區分，Beta 身分集中在 flavor 設定與 `tool/app_environment.sh`。分享連結 `/s/` 只屬於正式 App：iOS 由主站 AASA 的 `paths` 擋（Beta 只登記自己的回跳），Android 的 `assetlinks.json` 不分路徑，所以 `/s/` 的 App Link intent-filter 放在 `android/app/src/production/AndroidManifest.xml`、只合併進正式 flavor；兩條 workflow 用 bundletool 核對 aab（正式要有、Beta 不得有，`tool/workflow_guard.rb` 守門）。
- **Beta 圖示**（2026-12-20 owner 決定，兩平台一致）：Beta 的圖示是正式圖示左上角加橘色 BETA 緞帶（同 purrdr.ios ADR-0035），主畫面一眼分得出兩顆 App。圖檔由 `tool/make-beta-icon.swift` 從正式圖示產生：iOS 是 `AppIconBeta.appiconset`（beta 的三個 build configuration 指向它），Android 是 `android/app/src/beta/res/mipmap-*` 覆寫同名 launcher 圖；adaptive icon 的緞帶收進安全區，monochrome 的字鏤空。正式圖示改了要重跑這支程式。
- **合併 master 只出 Beta**（文件類變更除外）；**正式版只能手動、master、經 `mobile-release` 審核人**。刪除 `auto-release.yml`。
- **build 號 = 商店現況取大再加一**，公式只在 `tool/next-build-number.rb`：新號 = max(App Store Connect 這顆 App 的最大 build 號, Play 這個 package 所有軌道與已上傳 bundle 的最大 versionCode, 起點 − 1) + 1；起點正式 80,000（舊算式 `RUN_NUMBER * 100 + RUN_ATTEMPT` 在商店留下約 78,6xx）、Beta 1。`build-number` job 以既有的 App Store Connect API key 與 Play 服務帳戶唯讀查詢、只算一次，iOS 與 Android job `needs` 它共用同一個號，所以號碼只在真的上傳時才增長、兩個商店同號；Re-run 沿用同一次 run 存下的號碼（artifact `*-build-number-<run id>`），不重查。任一邊查詢失敗或回應看不懂就失敗、不上傳，沒有退路；上限 2,100,000,000（Android versionCode）。workflow 不得自行計算（`tool/workflow_guard.rb` 守門）。concurrency 固定排隊，所以查詢到上傳之間不會被別的 run 插隊。不需要新 secret，也不必手動確認商店最大號。
- **版本號只增不減，測過的 Beta 版號就是正式版號**（2026-12-20 owner 決定，#691，同 purrdr.ios#1429）：Beta 版號 = max(tag 算法, `VERSION`)；正式版不另取號，必須等於「同一個 commit 的 Beta 版號」且該 commit 的 Beta 已成功上傳（`tool/production-preflight.sh` 守門），只是不帶 beta 字樣。正式版打 `v<版本>` tag 後，下一個 Beta 從 tag+1 起算，所以兩條序列都不會倒退。build 號兩顆 App 各自計算。
- **Play 軌道**（2026-12-20 owner 決定）：Beta 只上 internal；正式版上傳 internal 後，同一個 build 推到封閉測試 `alpha`（外部測試人員，像 TestFlight 外部群組），不碰 production 軌道。
- **iOS 手動簽章**（2026-12-20 由雲端簽章改回，owner 決定）：原本用 API key 雲端簽章、不保管 p12 與 profile，但雲端簽章要 Admin 角色的 API key，現有 key 不是，正式版與 Beta 都卡在 `Cloud signing permission error`。改回 #687 之前驗證過的做法：匯出前把 `APPLE_DISTRIBUTION_CERTIFICATE_P12` 匯入這次 run 專用的 keychain，再以 `tool/download-profile.rb` 下載既有的 App Store 描述檔（只需讀取權限，不建立也不修改），`ios/ExportOptions.plist` 用名稱指定：正式「Tripline App Store CI」、Beta「Tripline Beta App Store CI」。代價是憑證與描述檔過期要人工更新；新增 capability 時描述檔也要重新產生。
- **產物沿用**：archive／aab 存成 artifact，Re-run 不重編；匯出與上傳逾時自動重試（iOS）。iOS 匯出與 Play 上傳都經 `tool/upload-with-retry.sh`（只有逾時類錯誤重試，共 2 次、間隔 60 秒（2027-01-02 由 3 次減為 2 次，減少佔用 runner），重複上傳視為成功，不用 `continue-on-error`）；Play 改用 fastlane supply 以便包進同一支腳本。上傳不等 Apple 處理完（沿用 ADR-0002 補充的 `wait-for-processing: false` 決定，#685）。
- **守門**：workflow 以 YAML 語法樹檢查（不容錯、鎖 commit、機密只在步驟層 env、concurrency；專屬必要項），每條規則有 mutation 測試；正式 artifact 掃描不含 stage 網址與 Beta 識別。
- **合併後不重跑相同內容的 CI**（2027-01-02）：master 的 push 若 tree 與 CI 已全部通過的 PR 完全相同，`mobile.yml` 在步驟層略過（`tool/ci-tree-tested.sh`），必要檢查仍會回報；查不到或不確定一律完整跑。只影響 master 的 CI，不影響 Beta 與正式版部署前的 CI 判斷。
- **CI 少佔 runner**（2027-01-02）：`mobile.yml` 只取消同一個 PR 被新推送蓋過的執行（master 的 push 與被 Beta／正式版呼叫時以 `run_id` 各自一組，不取消）；發版守門併入 `Analyze and test` 依序跑，PR 確定沒動 `tool/` 與 `.github/` 才略過（`tool/release-guards-needed.sh`），讀 `lib/`、`ios/`、`android/` 的 app 環境檢查每次都跑。Beta 與正式版的 concurrency 仍是固定 group、`cancel-in-progress: false`。

## 理由

這些是「不可以出錯」的不變式：以編譯設定與結構檢查強制，勝過靠文件與慣例。
