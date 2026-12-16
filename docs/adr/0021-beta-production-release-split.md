---
status: accepted
---

# 發版拆成 Beta 自動與正式手動，build 號與守門集中管理

部分取代 [ADR-0002](0002-decouple-store-upload-from-evidence-gates.md) 的 build 號公式與 VERSION 自動觸發。

## 決定

- **兩顆 App**：Beta（`com.raychiu.tripline.beta`，連 stage、OAuth client `tripline-mobile-uat`、永不送審）與正式。以 iOS／Android flavor 區分，Beta 身分集中在 flavor 設定與 `tool/app_environment.sh`。
- **合併 master 只出 Beta**（文件類變更除外）；**正式版只能手動、master、經 `mobile-release` 審核人**。刪除 `auto-release.yml`。
- **build 號 = 1,000,000 + `GITHUB_RUN_NUMBER`**，iOS／Android 共用、Re-run 不變。取代 `RUN_NUMBER * 100 + RUN_ATTEMPT`（Re-run 會產生新號，archive 沿用時反而不一致）。偏移量需對照 App Store Connect 與 Play 現有最大號。
- **iOS 雲端簽章**（API key），不再保管 p12 與 provisioning profile。
- **產物沿用**：archive／aab 存成 artifact，Re-run 不重編；匯出與上傳逾時自動重試（iOS）。Play 上傳沒有 job 內重試（會需要 `continue-on-error`），靠 Re-run 沿用 aab。
- **守門**：workflow 以 YAML 語法樹檢查（不容錯、鎖 commit、機密只在步驟層 env、concurrency；專屬必要項），每條規則有 mutation 測試；正式 artifact 掃描不含 stage 網址與 Beta 識別。

## 理由

這些是「不可以出錯」的不變式：以編譯設定與結構檢查強制，勝過靠文件與慣例。
