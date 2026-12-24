# App HIG 截圖（#531：#534～#536 新補場景＋既有場景重拍）

iOS 模擬器 iPhone 17（iOS 27，Debug build，393×852 pt @3x），整合測試 `integration_test/hig_screenshots_test.dart` 產生，全程走 mock repository，不碰 prod。
現有 188 個場景 × 淺／深 = 376 張 PNG，另有 `trips-list-hc`、`trip-timeline-hc` 的提高對比變體各淺深 2 張（共 4 張，不算場景），資料夾內共 380 張（縮到 603×1311 以控制體積）。其中 `components`、`ax-components-2x` 由整合測試自己拍，不在 `higScenes()` 內（`higScenes()` 為 186 個）。`report.tsv` 是**第一輪 102 個場景**當時的深淺色比對（全部 bytes 不同、像素差異 ≥ 98%、深色亮度明顯較低），之後新增的場景沒有補進去。數字由 `test/docs/hig_report_totals_test.dart` 對帳。

**#664 的八個 `bot-*` 場景是主機渲染**：本機沒有 iOS 26 模擬器 runtime（Xcode SDK 23C57 只接受 26.x），整合測試建不起來。改在 `flutter test`（flutter_tester）以同一批 `higScenes()` 場景、393×852 pt @3x 渲染根圖層存成 PNG，中文字與系統字一律用 `test/fixtures/fonts/noto-sans-tc` 的 Noto Sans TC，圖示載入 CupertinoIcons 與 MaterialIcons 字型，再縮到寬 603。字型、陰影與玻璃 shader 的細節與模擬器不同；有模擬器時應以整合測試重拍。（已由 #731、#740 以模擬器重拍取代。）

截圖產生器（`integration_test/hig_screenshots_test.dart`）已隨整合測試移除（#673），這批截圖無法再以腳本重跑；之後的截圖改為手動拍攝。

**前置條件（這次卡了 20 分鐘才發現）**：`ios/Flutter/Secrets.xcconfig`（gitignored）必須存在。沒有它，App 一啟動就 `fatalError("Missing GOOGLE_MAPS_IOS_API_KEY build setting")`，`flutter test` 等不到 VM service 而無限等待、沒有任何錯誤輸出。新的 git worktree 不會帶這個檔案。

## 接上新的 Bot（flutter#665）

`bot-connect-*` 10 個場景不是模擬器拍的：本機 Xcode 26.3 缺 iOS 26.2 模擬器平台，建置不了。改用 `flutter test` 渲染同一組 `higScenes()`（字型以 `test/fixtures/fonts/noto-sans-tc` 代替系統字，393×852 pt @3x），再縮到 603×1311。版面與文字可對照，字型、玻璃材質與真機不同。已由 #740 以模擬器重拍取代。

## 分帳 tab 外殼（trip-planner#1853）

`expense`、`expense-empty`、`expense-load-failed`、`expense-viewer` 4 個場景同樣以 `flutter test` 主機渲染（Noto Sans TC 代替系統字，393×852 pt @3x），縮到寬 603。

## 本機帳本、記支出、支出明細、分帳成員（trip-planner#1855）

新增 `expense-ledger`、`expense-needs-online`、`expense-add`、`expense-detail`、`expense-members` 5 個場景，並重拍 `expense`、`expense-viewer`（標題列多了「＋」「⋯」、viewer 改看帳本的寫入權限）。做法同上（主機渲染、Noto Sans TC、縮到寬 603）。當時標題列的文字按鈕有缺字方塊，已由 #715 重拍取代。

## 結算、還款與分帳的衝突處理（trip-planner#1856）

新增 `expense-summary`、`expense-settlement`、`expense-settlement-combined`、`expense-settlement-missing-rates`、`expense-settlement-settled`、`expense-repayment-add`、`sync-conflict-expense` 7 個場景，並重拍 `expense-ledger`（我的收支改成應收／應付）、`sync-conflict-sheet`、`sync-conflict-sheet-many`（右上改為「完成」）。做法同上（主機渲染、Noto Sans TC、縮到寬 603）；後兩張原本是模擬器拍的，當時改成主機渲染，已由 #715 重拍取代。

## 分帳審查修正（trip-planner#1827）

新增 `expense-member-edit`（編輯分帳成員：對應帳號、不能刪除時的說明）、`expense-add-currency-load-failed`（記支出時幣別清單載入失敗）2 個場景，並重拍 `expense-detail`（多了誰記錄與最後誰修改）。做法同上（主機渲染、Noto Sans TC、縮到寬 603）；當時標題列與橫幅裡的文字按鈕有缺字方塊，已由 #715 重拍取代。

## 分帳場景改用模擬器重拍（#715）

上面四節的 18 個分帳場景（17 個 `expense*` 與 `sync-conflict-expense`），加上同樣有缺字方塊的 `sync-conflict-sheet`、`sync-conflict-sheet-many`，共 20 個場景 × 淺／深 40 張，**全部改用 iOS 模擬器重拍**，取代先前的主機渲染：iPhone 17（iOS 26.3，Xcode 26.3，Debug build，402×874 pt @3x），縮到 603×1311，0.51.1 的程式碼。逐張看過，沒有缺字方塊。

- 做法：在用完即刪的 worktree 暫時加回 #673 移除的 `hig_screenshots_test.dart` 與 `integration_test` 依賴，跑同一批 `higScenes()`；沒有提交回 repo。Google Maps 金鑰用假值，這些場景沒有地圖。
- 截圖只含 App 畫面，沒有系統狀態列與鍵盤；`expense-add` 與 `expense-add-currency-load-failed` 下半部的空白是鍵盤的位置。
- 缺字原因：標題列與橫幅的文字按鈕沒有指定 `fontFamily`，`flutter test` 會改用沒有中文字的內建測試字型，只替系統字族載入 Noto Sans TC 蓋不到它。日後截圖以模擬器為準；不得已用主機渲染時，要另外處理這些文字並逐張確認沒有缺字方塊。

## 分帳版面修正（#719）

重拍 `expense-member-edit`（「名稱」標籤不再被卡片裁切）、`expense-settlement-combined`、`expense-settlement-missing-rates`（「儲存匯率」留內距）3 個場景，淺深共 6 張，做法與裝置同 #715（iOS 26.3 模擬器），逐張看過。`expense-add` 與 `expense-add-currency-load-failed` 也重拍比對，與現有的圖逐像素相同，沒有替換。

## 分帳版面細節（#721）

重拍 `expense-settlement`、`expense-settlement-combined`（建議轉帳上方只剩一條分隔線）、`expense-settlement-missing-rates`（匯率欄與分隔線留間距）、`expense-repayment-add`（「金額」「備註」外框在卡片內留內距）4 個場景，淺深共 8 張，做法與裝置同 #715（iOS 26.3 模擬器），逐張看過。`expense-member-edit`、`expense-settlement-settled`、`expense-summary` 也重拍比對，與現有的圖逐像素相同，沒有替換。最大字級的靠左對齊另以臨時場景在同一台模擬器看過，圖沒有收錄。

## 主分頁重拍與大字級金額（#731）

全部場景在 iOS 26.3 模擬器（iPhone 17）重拍一次，和現有的圖逐像素比對。行程、地圖、分帳、收藏、Bot 五個主分頁與時間軸的圖都還是 #716 之前的標題列，因此替換 33 個場景，加上 `trips-list-hc`、`trip-timeline-hc` 兩張提高對比變體，淺深共 70 張，逐張看過。`ax-trip-timeline-2x` 另含 hero 統計格上下排（#731）。

- 連續拍全部場景時，登入錯誤場景留下的錯誤橫幅狀態不會歸零，之後的頁面會少掉狀態列高度。替換用的圖是在每個場景前重設該狀態後另外拍的。
- 主分頁以外的場景沒有替換。其中蓋在主分頁上的 sheet（例如帳號、記支出），背景標題列仍是舊的。
- 分帳主頁與時間軸另以臨時場景用 3.2 倍字級分段捲動看過，圖沒有收錄。

## 收藏清單大字級（#739）

重拍 `ax-favorites-2x`，淺深共 2 張，做法與裝置同 #731（iOS 26.3 模擬器），逐張看過。`favorites` 也重拍比對，與現有的圖逐像素相同，沒有替換。3.2 倍字級的收藏清單與行程一覽「下一趟」hero 另以臨時場景在同一台模擬器分段捲動看過，圖沒有收錄。

## 全部場景重拍（#740）

先修截圖場景：`runHigScene` 與元件展示頁開始前都會清掉前一個場景留下的錯誤橫幅狀態，由 `test/flows/hig_scene_banner_state_test.dart` 守住，不必再逐場景另外拍。

再用 0.52.2 的程式碼在 iOS 26.3 模擬器（iPhone 17，402×874 pt @3x）把 163 個場景與兩張 `-hc` 變體一次拍完，做法同 #715，縮到寬 603 後與現有的圖逐像素比對：

- **替換 113 個場景**，淺深共 226 張，逐張看過。過期的原因是分頁列改為五個、標題列與玻璃鈕邊框、連結文字顏色、sheet 背後的標題列、帳號 hero、歡迎頁、行程表單與 Bot 連線流程改版。先前主機渲染的 `bot-*` 場景現在也都是模擬器拍的。
- **逐像素相同，沒有替換**：38 個場景與兩張 `-hc`，都是五個主分頁、時間軸與分帳的場景。
- **只有肉眼看不出的渲染差異，沒有替換**：`app-lock-locked`、`app-lock-locked-ax-2x`、`components`、`ax-components-2x`、`expense-add-currency-load-failed`、`sync-conflict-expense`、`sync-conflict-sheet`、`sync-conflict-sheet-many`。前四張仍是11 月 4 日那一輪的圖。
- **只差當天日期，沒有替換**：`expense-add`、`expense-repayment-add`、`bot-my-bots`、`bot-my-bots-expiring`。

## 重拍時發現的 App 問題（#744）

修正 #740 重拍時看到的版面與文字問題後，用修正後的程式碼在同一台 iOS 26.3 模擬器把全部場景重拍一次，做法同 #740，逐像素比對後替換 24 個場景，淺深共 48 張，逐張看過：

- **歡迎頁**：`auth-welcome`、`auth-login`、`auth-login-error`、`ax-login-2x`、`ax-welcome-2x`。對話泡泡的兩行字置中；登入失敗的橫幅下方不再多一段狀態列高度的空白。
- **Bot 連線**：`bot-connect-trip-range` 列出行程標題；`bot-connect-name-expiry`、`bot-connect-limit-reached` 的名稱欄上下留 12pt。
- **日期與時間選擇器**：`create-trip-date-picker`、`note-edit-date-picker`、`note-edit-time-picker`。星期列緊接月份列；「取消」與打勾鈕離左右緣都是 20pt。日期顯示拍攝當天所在的月份。
- **行程標題與 Email**：`trip-audit-load-failed` 顯示行程標題；`ax-account-home-2x` 的 Email 從 @ 前換行。
- **半形逗號改全形**：`ax-share-manage-2x`、`collab-load-failed`、`share-create-failed`、`share-created-card`、`share-custom-expiry-missing`、`share-list-load-failed`、`share-manage`、`share-revoke-confirm`、`trip-edit-delete-day-confirm`、`trip-edit-finish-blocked-confirm`、`trip-edit-save-failed`。

其餘場景沒有替換：127 個場景逐像素相同；8 個只有肉眼看不出的渲染差異、4 個只差當天日期，名單與 #740 相同。

## 地圖樣式選單（#762）

新增 `trip-map-type-menu`，淺深共 2 張，以 `flutter test` 主機渲染（Noto Sans TC 代替系統字，393×852 pt @3x），縮到寬 603，逐張看過。`trip-map`、`trip-map-route-failed`、`ax-trip-map-2x` 等地圖場景多了一顆地圖樣式鈕，現有的圖沒有重拍。

## 新標題列與表單（flutter#753）

新增 `trip-create-destinations`、`trip-create-currencies`、`trip-create-discard-menu`、`trip-create-submitting`，淺深共 8 張，做法同 #762。`trip-create`、`create-trip-date-picker`、`trip-edit*`、`ax-trip-create-2x` 改成新標題列與底部視窗，已在 flutter#754 重拍。

## 搜尋欄（flutter#755）

新增 `trips-list-searching`、`trip-switcher`，淺深共 4 張，做法同 #762。行程清單、收藏、探索、選目的地的搜尋欄改成 44pt 灰底膠囊，現有的圖沒有重拍。

## 第一輪我實際用眼睛看過的畫面（當時其餘 190+ 張沒有逐張檢視；之後各輪已逐張看完，見逐張檢查報告）

淺色：`entry-edit`、`global-map`、`account-logout-confirm`、`auth-reset-password-success`、`collab`、`trip-health-findings`。
（`chat-voice-consent`、`entry-add` 已縮圖但沒有開。）

| 畫面 | 觀察 | 對照檢查表 |
|---|---|---|
| `account-logout-confirm` | 標準 alert：標題、一行說明、左「取消」右紅色「登出」。符合預期。 | 破壞性確認 |
| `collab` | 角色選擇 chip「共編成員／檢視成員」畫面上高約 35pt，低於 44pt；但觸控量測回報 0 違規，因為量的是語意節點範圍，可能比畫出來的大。**畫面尺寸與量測結果不一致，需人確認實際可點區域。** | A1 |
| `trip-health-findings` | 第二張建議卡（低風險）寬度只有第一張的約一半，兩張卡寬不一致，疑似版面缺陷。 | 版面一致性 |
| `entry-edit` | （已於 #547 改為整頁 modal，重拍後沒有分頁列；原觀察：帶「取消／儲存」的 modal 表單底下仍顯示底部分頁列。） | modal 與 tab bar |
| `global-map` | 地圖區域是測試用的「Google Map fixture」文字，不是真地圖，只能看疊在地圖上的控制項與底部卡片。 | — |
| `auth-reset-password-success` | 成功頁頂端仍有返回鈕，頁面大片留白，主按鈕「前往登入」。 | — |

上表的「觀察」是我看圖得出的判斷，沒有逐條對照 HIG 原文；「對照檢查表」欄只是指出可能相關的項目。

## 沒做的

- （第一輪當時）約 190 張沒有人或我逐張看過；之後已逐張看完，結論在逐張檢查報告。
- 觸控目標以外的檢查（字級、對比、標籤、Dynamic Type）沒有量測。
- 舊截圖（`docs/qa/2026-10-hig-screenshots/`）沒有刪，兩批並存；已登入場景在 widget test 框架曾被生物辨識詢問蓋住（見 #540），這批重拍的截圖來自整合測試，沒有逐張確認是否同樣被蓋住。

## 提高對比（#550）

`--dart-define=HIG_HC=true` 以「提高對比」拍攝，檔名加 `-hc` 後綴（目前只有 `trips-list-hc`、`trip-timeline-hc`，看分頁列選中標籤與日期條選中字）。

## 停留點卡片與就地編輯（flutter#760）

新增 `trip-stop-expanded`、`trip-stop-time-edit`、`trip-stop-note-failed`、`trip-stop-viewer`、`ax-trip-stop-expanded-2x`，並重拍 `trip-timeline`，淺深共 12 張，做法同 #762。主機渲染的平台是 Android，所以只有 Google 鈕，iPhone 與 iPad 另有 Apple 鈕。

## 編輯行程與新增行程（flutter#754）

新增 `trip-create-flexible`、`trip-edit-days`、`trip-edit-shift-preview`、`trip-edit-publish-confirm`，並重拍 `trip-create`、`trip-create-*`、`create-trip-date-picker`、`trip-edit`、`trip-edit-*`、`ax-trip-create-2x`，淺深共 32 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。

## 選單（flutter#761）

新增 `trip-menu`、`trip-menu-viewer`、`trip-card-menu`、`trip-card-hold`、`trip-stop-menu`、`trip-stop-hold`、`trip-sort`、`ax-trip-card-menu-2x`、`ax-trip-stop-menu-2x`，並重拍 `entry-move`（標題改為「移到其他天」），淺深共 20 張，做法同 #762。

## 登出其他所有裝置（flutter#769）

新增 `account-sessions-revoke-others-confirm`、`account-sessions-revoke-others-failed`、`account-sessions-offline`，並重拍 `account-sessions`，淺深共 8 張，做法同 flutter#754。

## 帳號統計（flutter#770）

新增 `account-home-stats-loading`、`account-home-stats-failed`，並重拍 `account-home`、`ax-account-home-2x`，淺深共 8 張，做法同 flutter#754。

## 新增停留點（flutter#758）

新增 `entry-add-with-custom`、`entry-add-custom-incomplete`、`entry-add-partly-failed`、`entry-add-custom`、`entry-add-address-candidates`、`entry-add-address-missing`、`ax-entry-add-custom-2x`，並重拍 `entry-add`，淺深共 16 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。地圖是測試用的替代畫面。

## 分帳（flutter#763）

新增 `expense-add-discard-menu`、`expense-add-date`、`expense-add-split-equal`、`expense-add-split-exact`、`expense-add-split-percent`、`expense-add-split-shares`、`expense-delete-confirm`、`expense-repayment-edit`、`expense-rates`、`ax-expense-2x`、`ax-expense-add-2x`、`ax-settlement-2x`，並重拍 `expense`、`expense-viewer`、`expense-ledger`、`expense-add`、`expense-detail`、`expense-add-currency-load-failed`、`expense-summary`、`expense-settlement`、`expense-settlement-combined`、`expense-settlement-missing-rates`、`expense-settlement-settled`、`expense-repayment-add`、`sync-conflict-expense`、`sync-conflict-sheet`、`sync-conflict-sheet-many`，淺深共 54 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。

## 登出其他裝置前驗證身分（flutter#769）

新增 `account-sessions-password`、`account-sessions-no-password`、`account-session-offline`，淺深共 6 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。

## 編輯停留點、管理地點與換景點（flutter#756）

新增 `entry-edit-time`、`entry-edit-invalid-time`、`entry-edit-discard-menu`、`entry-edit-delete-confirm`、`ax-entry-edit-2x`、`entry-pois-menu`、`entry-swap`、`entry-swap-failed`、`entry-swap-custom`、`ax-entry-pois-2x`，並重拍 `entry-edit`、`entry-pois`、`entry-alternate-remove-confirm`、`poi-info-edit-sheet`、`entry-edit-sheet`、`entry-edit-sheet-remote-conflict`、`entry-edit-overwrite-confirm`，淺深共 34 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。地圖是測試用的替代畫面。

## 移動與複製停留點（flutter#757）

新增 `entry-move-custom`、`entry-move-failed`、`ax-entry-move-2x`，並重拍 `entry-move`、`entry-copy`，淺深共 10 張，做法同 flutter#756，逐張看過。

## 交通方式（flutter#759）

新增 `travel-edit-manual`、`travel-edit-other`、`travel-edit-discard-menu`、`travel-edit-failed`、`ax-travel-edit-2x`，並重拍 `travel-edit-sheet`、`travel-edit-overwrite-confirm`，淺深共 14 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。

## 行程筆記（flutter#763）

新增 `trip-notes-flights`、`trip-notes-lodgings`、`trip-notes-reservations`、`trip-notes-pretrip`、`trip-notes-emergency`、`trip-notes-empty`、`trip-notes-viewer`、`note-edit-lodgings`、`note-edit-reservations`、`note-edit-pretrip`、`note-edit-emergency`、`note-edit-discard-menu`、`note-edit-failed`、`ax-note-edit-2x`，並重拍 `trip-notes`、`note-edit-sheet`、`note-edit-date-picker`、`note-edit-time-picker`、`note-delete-confirm`、`note-edit-overwrite-confirm`、`ax-trip-notes-2x`，淺深共 42 張，以主機渲染（393×852 pt @2x），縮到寬 603，逐張看過。

## 探索的推薦景點（flutter#771）

新增 `explore-search-results`、`explore-search-no-results`、`explore-search-failed-keeps-results`、`explore-quota-exhausted`，並重拍 `explore`、`explore-empty-results`、`explore-search-failed`、`explore-custom-region-sheet`、`ax-explore-2x`，淺深共 18 張，做法同 flutter#756，逐張看過。

## 探索載入更多（flutter#772）

新增 `explore-load-more`、`explore-load-more-failed`，並重拍 `explore`、`explore-search-results`、`explore-search-failed-keeps-results`、`ax-explore-2x`，淺深共 12 張，做法同 flutter#756，逐張看過。

## 共編、分享、收藏、探索、帳號與 Bot（flutter#764）

新增 `favorites-selecting`、`collab-members`，並重拍 `account-change-password`、`account-delete-dialog`、`account-delete-preview-failed`、`account-developer-app-new`、`account-developer-apps`、`account-home-security`、`account-home-stats-failed`、`account-home-stats-loading`、`account-home`、`account-logout-confirm`、`account-session-offline`、`account-session-revoke-confirm`、`account-sessions-load-failed`、`account-sessions-no-password`、`account-sessions-offline`、`account-sessions-password`、`account-sessions-revoke-others-confirm`、`account-sessions-revoke-others-failed`、`account-sessions`、`account-settings-appearance`、`account-settings-notifications`、`account-settings-profile`、`add-to-trip-direct`、`add-to-trip-invalid-favorite`、`add-to-trip-missing-data`、`add-to-trip-time-conflict-alert`、`ax-account-appearance-2x`、`ax-account-home-2x-bottom`、`ax-account-home-2x`、`ax-account-notifications-2x`、`ax-explore-2x`、`ax-favorites-2x`、`ax-share-manage-2x`、`bot-connect-discard-confirm`、`bot-connect-done`、`bot-connect-limit-reached`、`bot-connect-method`、`bot-connect-name-expiry`、`bot-connect-oauth`、`bot-connect-rebuild-revoke-confirm`、`bot-connect-scopes`、`bot-connect-trip-range`、`bot-detail-expiring`、`bot-detail-oauth`、`bot-detail-token`、`bot-logged-out`、`bot-my-bots-empty`、`bot-my-bots-expiring`、`bot-my-bots`、`bot-revoke-confirm`、`collab-load-failed`、`collab-remove-member-confirm`、`collab-revoke-invite-confirm`、`collab`、`developer-app-delete-confirm`、`entry-add-custom`、`entry-edit-invalid-time`、`entry-edit-time`、`entry-move-custom`、`expense-member-edit`、`expense-members`、`expense-repayment-add`、`expense-repayment-edit`、`explore-custom-region-sheet`、`explore-empty-results`、`explore-load-more-failed`、`explore-load-more`、`explore-quota-exhausted`、`explore-search-failed-keeps-results`、`explore-search-failed`、`explore-search-no-results`、`explore-search-results`、`explore`、`favorites-filter-sheet`、`favorites-load-failed`、`favorites-remove-confirm`、`favorites-removed-notice`、`favorites`、`note-edit-time-picker`、`share-create-failed`、`share-created-card`、`share-custom-expiry-missing`、`share-edit-sheet`、`share-list-load-failed`、`share-manage`、`share-revoke-confirm`、`trip-audit-empty`、`trip-audit-load-failed`、`trip-audit`、`trip-map-route-failed`、`trip-stop-time-edit`、`trip-switcher`，淺深共 188 張，做法同 flutter#754，逐張看過。
