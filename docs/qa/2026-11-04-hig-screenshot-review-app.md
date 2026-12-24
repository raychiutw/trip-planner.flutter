# App 截圖逐張檢查報告（#531／#537 素材）

檢查日期：2026-11-04。對象：[`2026-11-04-hig-screenshots/`](2026-11-04-hig-screenshots/) 的 140 個場景（淺色、深色各一張，iPhone 17 模擬器；另有 2 個場景的「提高對比」變體 `-hc` 圖，不算場景，見該資料夾 README）。依據：[HIG 檢查表](../research/2026-11-04-hig-screen-checklist.md)。

## 怎麼檢查的

把每個場景的淺色與深色拼成一張並排圖，由我逐張目視，對照檢查表的條目（D 導覽與 sheet、E 按鈕、F 輸入、G alert 與錯誤、H 深色模式等）。能自動算的只算了兩類：

- 對比：對少數可疑文字取前景與背景像素，用 WCAG 公式算比值（見各條說明）。
- 兩張圖是否相同：用 SHA-1。

觸控目標另有 `test/flows/hig_scene_guidelines_test.dart` 守門，本報告不重複。

## 結果總覽

| 結論 | 場景數 |
|---|---|
| 符合 | 45 |
| 未見明顯問題 | 179 |
| 疑慮 | 1 |
| 張力（與檢查表建議衝突，但屬已知專案決策） | 11 |
| 已處理（#547，`entry-add`／`entry-copy`／`entry-edit`／`entry-move` 改整頁 modal 後重拍） | 4 |
| 已處理（#574 第一批，A12、A13、A16、A17 後重拍） | 5 |
| 已處理（#574 第二批，A20～A27 後重拍） | 6 |
| 無法判讀 | 4 |
| 場景無效（截圖沒有證明想證明的畫面） | 0（原 3 個已修並重拍） |
| 未看 | 0 |
| **合計** | **255** |

合計等於下方逐場景表的列數，也等於 `light/`、`dark/` 各自的非 `-hc` 截圖數與 `higScenes()` 的場景數；`test/docs/hig_report_totals_test.dart` 守住這個等式。

142 個場景全部看過，分十一輪：第一輪看 72 個、第二輪補看 30 個（含 20 個 `ax-*` 大字級場景）、第三輪補 8 個彈出層場景、第四輪補 4 個不可復原動作的確認框、第五輪補 11 個（生物辨識、登入裝置與開發者 App 的確認框、左滑刪除、六種表單 sheet）、第六輪（#546／#549）重拍 `trip-edit` 並補 `trip-edit-save-failed`（`trip-edit` 由疑慮轉符合，總數 +1）、第七輪（#558／#560）補 4 個：`sync-conflict-sheet`、`sync-conflict-sheet-many`、`add-to-trip-time-conflict-alert`、`trip-edit-delete-day-confirm`、第八輪（#559／#561）補 4 個：`entry-edit-sheet-remote-conflict`、`entry-edit-overwrite-confirm`、`note-edit-overwrite-confirm`、`travel-edit-overwrite-confirm`、第九輪（#549 補圖）補 1 個：`trip-edit-finish-blocked-confirm`、第十輪（#529）補 1 個：`account-change-password`、第十一輪（#390）補 6 個：`chat-ai-data-consent-sheet`、`chat-ai-data-owner-missing-sheet`、`trip-health-ai-data-consent-sheet`、`account-ai-data-settings`、`account-ai-data-settings-stale`、`account-ai-data-withdraw-confirm`。**#544 修正並全量重拍後**重算過一次判定（修正前：符合 34、疑慮 13）。上列各輪次的加總是 72＋30＋8＋4＋11＋1＋4＋4＋1＋1＋6＝142；之後 #646 讓設定頁關閉生物辨識登入不再跳確認框，移除「關閉生物辨識登入」確認框場景（原列張力），為 141；#647 移除登入後「要不要開 App 鎖」的詢問，刪掉 `app-lock-enable-prompt` 場景（原列張力），為 140；#659 內建 AI 聊天退場，移除 `chat`、`ax-chat-2x`、`chat-voice-consent`、`chat-ai-consent-sheet`、`chat-ai-data-consent-sheet`、`chat-ai-data-owner-missing-sheet` 六個場景，為 134；#660 健檢改由 Bot 處理、不再跳 AI 資料同意，刪掉 `trip-health-ai-data-consent-sheet` 場景（原列已處理），為 133；#661 AI 資料同意退場，刪掉 `account-ai-data-settings`、`account-ai-data-settings-stale`（原列已處理）與 `account-ai-data-withdraw-confirm`（原列符合）三個場景，為 130；#664 帳號設定移除「已連結的應用程式」，刪掉 `account-connected-apps`、`account-connected-app-revoke-confirm`（原列皆符合），新增我的 Bot 八個場景 `bot-logged-out`、`bot-my-bots`、`bot-my-bots-empty`、`bot-my-bots-expiring`、`bot-detail-token`、`bot-detail-oauth`、`bot-detail-expiring`、`bot-revoke-confirm`，為 136，這八張是主機渲染（見截圖資料夾 README），不是模擬器截圖；第十二輪（flutter#665）補「接上新的 Bot」流程 10 個場景，為 146；flutter#677 刪掉「誰會使用這個 Bot？」這一步，移除 `bot-connect-audience-group`（原列未見明顯問題），現為 145。這 10 個場景的截圖同樣不是模擬器拍的（本機缺 iOS 26.2 模擬器平台），改由 `flutter test` 以 Noto Sans TC 渲染同一組 `higScenes()`、縮成相同尺寸，字型與材質和真機不同，只作版面與內容證據。

#740 用 iOS 26.3 模擬器把全部 163 個場景重拍比對，替換其中 113 個並逐張看過：5 個歡迎頁相關場景由符合轉疑慮，3 個 `bot-connect-*` 由未見明顯問題轉疑慮，其餘判定不變。

#744 修正上述問題後再把全部場景重拍比對，替換 24 個並逐張看過：上列 8 個場景改回原判定，其餘判定不變。

B2（放大 200%）逐張看過：能判讀的 `ax-*` 場景沒有截斷（`ax-trip-map-2x` 因地圖是 fixture 除外），分段控制元件在大字級改垂直堆疊是刻意設計。「未見明顯問題」只代表目視沒看到，沒有量字級，也沒有逐一量對比。

## 需要處理的發現

| # | 場景 | 條目 | 發現 | 證據強度 |
|---|---|---|---|---|
| 1 | `auth-signup` | F5 | **已修（#544）**：空表單、未勾同意時「建立」仍可按 | 看圖加程式碼（`account_flow_screens.dart:145`） |
| 2 | `auth-reset-password-expired` | — | **已修**：場景 stub 用錯 error code，畫面顯示的不是過期提示 | 看圖加程式碼（`:541-546`） |
| 3 | `trip-map-route-failed` | — | **已修**：與 `trip-map` 位元組相同，沒有失敗畫面（根因：fixture 湊不出相鄰兩點） | SHA-1 相同 |
| 4 | `trip-edit` | D10、G5 | **已修（#546、#549）**：改為即時儲存，標題列只有「完成」，說明文字不再互相矛盾 | 看圖（畫面文字）加紅燈測試 |
| 5 ✅ | `entry-add`／`entry-edit`／`entry-copy`／`entry-move` | D12 | modal 式表單下方仍顯示底部分頁列（#547 已改為整頁 modal） | 看圖 |
| 6 | `account-sessions` | C1 | **已修（#544）**：「管理已連結應用」4.36:1，低於 4.5:1；且該卡疑似帶按下／焦點外框 | 像素量測加看圖 |
| 7 | `account-connected-apps` | C4、H2 | **已修（#544）**：深色下 scope 標籤沒有膠囊底；列內圖示與標題錯位 | 看圖 |
| 8 | `trip-health-findings` | 版面 | **已修（#544）**：第二張建議卡只有第一張一半寬 | 看圖 |
| 9 | `oauth-consent-invalid` | D3 | **查過不改（#544）**：本來就沒有上一頁，已有「返回行程列表」；沒有返回鈕或導覽列，只有頁內連結 | 看圖 |
| 10 | `trip-map`、`trip-map-route-failed`（重拍前的舊圖） | C1 | 玻璃元件量得 2.07～2.74:1，但背景是測試用純色，**不能當作對真實地圖的結論** | 像素量測，結論受限 |
| 11 | `add-to-trip-invalid-favorite`、`add-to-trip-missing-data` | G6、G7 | **已修（#544，分頁列部分屬 A4）**：錯誤有說明原因（G6 符合），但只有一行灰字，沒有圖示、重試或返回，底部分頁列仍顯示；「缺下一步動作」在檢查表沒有直接對應條目 | 看圖 |
| 12 | `ax-favorites-2x` | — | **已修**：場景沒有餵資料流，只拍到載入骨架，不是 2x 的清單畫面 | 看圖加程式碼對照 `favorites` 場景 |
| 13 | `ax-public-share-2x` | B2 | **已修（#544）**：「登入後複製行程」折行剩孤字，與圖示鈕擠同列 | 看圖 |
| 14 | `collab-load-failed` | F5 | **已修（#574 A12）**：「新增」鈕在 Email 為空時仍可按 | 程式碼加獨立複核 |
| 15 | `explore-search-failed` | G6 | **已修（#574 A13）**：錯誤訊息沒說原因 | 程式碼加獨立複核 |

第 2、3、12 項是**證據本身的缺陷，已於重拍後修正**（場景沒有證明想證明的畫面），不是 App 缺陷。這三個場景原本的守門（proof）只確認「畫面上有錯誤元素」或根本沒有 proof；現在 proof 都改成確認想證明的那一種，並用 mutation（把修正改回去）驗過會轉紅。

與專案決策有張力（非新發現）：`account-home`、`account-home-security` 有生物辨識開關與外觀設定（F7、H1）。

## 逐場景結果

> **更新（#551）**：下表「屬 T2（#551）」的確認框已處理：alert 的破壞性動作改用 Tripline 破壞性紅（淺 `#D70015`、深 `#FF6961`），重拍後逐張看過，不再偏橘、與帳號頁的紅一致；action sheet 本來就用 error 色，重拍與先前相同。這些場景的結論由「張力」改為符合，未列入的品牌色動作按鈕（約 4.0～4.4:1）是已知例外。

| 場景 | 檢視 | 結論 | 檢查表 | 說明 |
|---|---|---|---|---|
| `account-delete-dialog` | 淺深已看（flutter#764 主機渲染） | 符合 | G2、G3、G4 | alert／action sheet 結構、取消在 leading、破壞性動作用紅字，目視符合 |
| `account-developer-app-new` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `account-developer-apps` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `account-home-security` | 淺深已看（flutter#764 主機渲染） | 張力 | F7、H1 | 有「生物辨識 解鎖」開關（F7 建議避免）與「外觀」淺／深色設定（H1 建議避免）；已知專案決策，非新發現 |
| `account-home` | 淺深已看（flutter#764 主機渲染） | 張力 | F7、H1 | 上方為帳號 hero（頭像、Email、行程、旅程、旅伴三格統計）；有「生物辨識 解鎖」開關（F7 建議避免）與「外觀」淺／深色設定（H1 建議避免）；已知專案決策，非新發現 |
| `account-home-stats-loading` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 三格先寫「…」，不顯示 0，版面高度不變，下方設定照常可用 |
| `account-home-stats-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 統計區寫「無法載入統計」與「重試」，不顯示 0，下方設定照常可用 |
| `account-logout-confirm` | 淺深已看（flutter#764 主機渲染） | 符合 | G2、G3、G4 | alert／action sheet 結構、取消在 leading、破壞性動作用紅字，目視符合 |
| `account-sessions-load-failed` | 淺深已看（flutter#764 主機渲染） | 符合 | — | 重拍後深色錯誤面板文字對比達標（#544 A5） |
| `account-sessions` | 淺深已看（flutter#764 主機渲染） | 符合 | C1 | 目前裝置與其他裝置分成兩組；下方紅字「登出其他所有裝置」 |
| `account-sessions-revoke-others-confirm` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 確認框說明目前裝置不受影響、其他裝置會回到登入畫面；取消在左、紅字「登出全部」在右 |
| `account-sessions-revoke-others-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 清單保留，按鈕上方的紅底橫幅說明其他裝置可能仍保持登入，右側「重試」 |
| `account-sessions-password` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | Face ID 沒通過後改輸入帳號密碼；密碼錯留在原地，紅字說明，欄位清空、「登出全部」變淡 |
| `account-sessions-no-password` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 帳號沒有密碼時說明原因，右側「設定密碼」 |
| `account-session-offline` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 裝置詳情離線時「登出此裝置」變灰，下方說明原因 |
| `account-sessions-offline` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 按鈕原位變灰，下方說明連線後才能登出其他裝置 |
| `account-change-password` | 淺深已看（flutter#764 主機渲染） | 符合 | F、G | 首拍時說明字被截成一行加省略號；已加 `helperMaxLines` 並改全形逗號、重拍，現在完整換行。僅看圖，未量字級與對比 |
| `account-settings-appearance` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `account-settings-notifications` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `account-settings-profile` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `add-to-trip-direct` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | ✕ 與 ✓ 視窗：地點、行程、日期、開始與結束（24 小時制） |
| `add-to-trip-invalid-favorite` | 淺深已看（flutter#764 主機渲染） | 符合 | G6、G7 | 重拍後用專案的 TpStateView：警示圖示、原因與「返回」鈕；底部分頁列仍顯示（屬 A4 待決定）（#544 A2 已修） |
| `add-to-trip-missing-data` | 淺深已看（flutter#764 主機渲染） | 符合 | G6、G7 | 重拍後用專案的 TpStateView：警示圖示、原因與「返回」鈕；底部分頁列仍顯示（屬 A4 待決定）（#544 A2 已修） |
| `app-lock-locked-ax-2x` | 淺深已看 | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `app-lock-locked` | 淺深已看 | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `auth-check-email` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-forgot-password` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-login-error` | 淺深已看（#740、#744 模擬器重拍） | 符合 | F3、G6 | 錯誤改為頂部橫幅，有文字說明與「關閉」；橫幅下方多留的狀態列高度空白已修正（#744）；對話泡泡兩行字上下留白一致（#744） |
| `auth-login` | 淺深已看（#740、#744 模擬器重拍） | 符合 | F3 | 登入入口已併入歡迎頁，畫面同 `auth-welcome`；對話泡泡兩行字上下留白一致（#744） |
| `auth-reset-password-expired` | 淺深已看（重拍；#740 模擬器重拍） | 符合 | G6 | 重拍後顯示「重設連結無效或已過期」與「重新申請」，錯誤就地呈現，原因與下一步都有。場景 stub 已改丟 `RESET_TOKEN_INVALID`，proof 改成確認該段文字 |
| `auth-reset-password-success` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-reset-password` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-signup` | 淺深已看（重拍；#740 模擬器重拍） | 符合 | F5 | 重拍後建立鈕停用（淺深皆灰），勾選框下方有說明「請先同意個資條款，才能建立帳號。」（#544 A1 已修）；（#574 第二批）兩條提示字改用共用 `TpFieldHint`（內縮 16、頂端留 4）；重拍淺深已看 |
| `auth-verify-email-incomplete` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-verify-email-success` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-verify-email` | 淺深已看（#740 模擬器重拍） | 符合 | D3、D4 | 返回用標準符號、單一 prominent 動作在右上；文字說明齊全 |
| `auth-welcome` | 淺深已看（#740、#744 模擬器重拍） | 符合 | F3 | 歡迎頁：沒有密碼欄（OAuth 瀏覽器登入）；對話泡泡兩行字上下留白一致（#744） |
| `ax-account-appearance-2x` | 淺深已看（flutter#764 主機渲染） | 符合 | B2 | 2x 下選項不截斷，勾選清楚 |
| `ax-account-home-2x-bottom` | 淺深已看（flutter#764 主機渲染） | 符合 | B2 | 捲到底仍完整，登出與刪除帳號的紅色在深淺兩色都清楚 |
| `ax-account-home-2x` | 淺深已看（flutter#764 主機渲染） | 符合 | B2 | 長文換行、列高跟著長，沒有截斷，可捲動；hero 的 Email 從 @ 前換行，不再只剩一個字母獨自一行（#744）；三格統計改成上下排，名稱與數字都完整 |
| `ax-account-notifications-2x` | 淺深已看（flutter#764 主機渲染） | 符合 | B2 | 說明文字換行，開關仍在右側可點 |
| `ax-components-2x` | 淺深已看 | 未見明顯問題 | B2 | 分段控制在大字級改垂直堆疊（`tp_segmented_control.dart:106` 的刻意設計）；選中態只靠底色 |
| `ax-explore-2x` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | B2 | 名稱、分類與地址換行，按鈕移到上一列，沒有截斷；分類膠囊橫向可捲 |
| `ax-favorites-2x` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | B2 | 2x 的收藏清單：圖示與「⋯」在第一行，店名與地址用整列寬度完整顯示（#739） |
| `ax-invite-2x` | 淺深已看（#740 模擬器重拍） | 符合 | B2 | 卡片與按鈕折行不截斷 |
| `ax-login-2x` | 淺深已看（#740、#744 模擬器重拍） | 符合 | B2 | 畫面同 `ax-welcome-2x`：標題、內文與按鈕完整；對話泡泡兩行字上下留白一致（#744） |
| `ax-public-share-2x` | 淺深已看（重拍；#740 模擬器重拍） | 符合 | B2、版面 | 重拍後大字級下複製鈕獨立一列、不再折出孤字（#544 A9 已修） |
| `ax-share-manage-2x` | 淺深已看（flutter#764 主機渲染） | 符合 | B2 | 分段控制堆疊、標籤欄位不截斷 |
| `ax-trip-create-2x` | 淺深已看（flutter#754 主機渲染） | 符合 | B2 | 標籤與值上下排、分段控制堆疊，沒有截斷 |
| `ax-trip-map-2x` | 淺深已看（#731 模擬器重拍） | 無法判讀 | — | 背景是測試用地圖 fixture，玻璃元件的對比與層次不能下結論；底部卡片文字折行正常 |
| `ax-trip-notes-2x` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | B2 | 五類方塊改成一欄，數量與名稱完整，沒有截斷 |
| `ax-note-edit-2x` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | B2 | 名稱與內容改成上下排，日期膠囊換到下一行，沒有截斷 |
| `ax-travel-edit-2x` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | B2 | 每列跟著長高，圖示、名稱與打勾都完整 |
| `ax-trip-print-2x` | 淺深已看（#740 模擬器重拍） | 符合 | B2 | 內容折行正常 |
| `ax-trip-card-menu-2x` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 整份選單放得下，三格快捷維持並排，沒有截斷 |
| `ax-trip-stop-menu-2x` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 整份選單放得下，項目不折行，變淡的項目看得出來 |
| `ax-trip-stop-expanded-2x` | 淺深已看（flutter#760 主機渲染） | 未見明顯問題 | — | 重點那一行折行，時間維持一行；備註與訂位完整換行 |
| `ax-trip-timeline-2x` | 淺深已看（#731 模擬器重拍） | 符合 | B2 | 時間軸與停留點卡片折行不截斷；hero 統計格上下排（#731） |
| `ax-trips-list-2x` | 淺深已看（#731 模擬器重拍） | 符合 | B2 | 分段控制堆疊；卡片高度跟著長 |
| `ax-trips-list-3x` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | B2 | 標題折成兩行；底部分頁列蓋住最後一張卡（可捲動），標籤彼此貼近 |
| `ax-welcome-2x` | 淺深已看（#740、#744 模擬器重拍） | 符合 | B2 | 大標與內文折行、按鈕完整；對話泡泡兩行字上下留白一致（#744） |
| `bot-detail-expiring` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | C1、H2 | 到期日列右側「即將到期」標籤，群組下方灰字提示用「重新建立」；顏色不是唯一資訊（有文字） |
| `bot-detail-oauth` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D3 | 固定 detail bar 帶返回；類型、授權時間、完整存取範圍與行程範圍分組；只有「撤銷」，紅字放最後一組 |
| `bot-detail-token` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D3 | 同上，存取權杖另有末四碼、建立／到期／最後使用；「重新建立」與紅字「撤銷」各自一組 |
| `bot-logged-out` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 未登入：「Bot 連線」hero 說明用途與「登入」鈕；沒有帳號入口 |
| `bot-my-bots-empty` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 上方「Bot 連線」hero 內有「接上新的 Bot」；空清單在「我的 Bot」群組內說明下一步 |
| `bot-my-bots-expiring` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | C1 | 「即將到期」用重點標籤（`TpTag` emphasized）與類型標籤並排，文字可辨識，不只靠顏色 |
| `bot-my-bots` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | C4、H2 | 上方「Bot 連線」hero；下方設定列樣式的清單：名稱、連線方式標籤（存取權杖／帳號登入）、權限摘要與行程範圍、時間；清單列上沒有撤銷鈕 |
| `bot-revoke-confirm` | 淺深已看（flutter#764 主機渲染） | 符合 | G2、G3、G4 | alert 結構、取消在 leading、「撤銷」用破壞性紅；說明帶對象名稱、後果與「無法復原」（規格決策 8） |
| `collab-load-failed` | 淺深已看（flutter#764 主機渲染） | 已處理（#574 第一批） | F5 | **已處理（#574 A12）**：Email 未填時「新增」停用，欄位下方就地說明「請先輸入 Email，才能新增成員。」（做法同 A1）；重拍 `collab` 場景淺深已看 |
| `collab` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 手機子頁：左上 ‹、標題置中；成員列尾直接是角色，下方是邀請與「分享連結」入口 |
| `collab-members` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 有名稱、只有 Email 的成員與待接受邀請並列；擁有者列尾是文字，其餘可直接改角色 |
| `components` | 淺深已看 | 未見明顯問題 | — | 元件示範頁；右上角 DEBUG 角標是 debug build 的標示，不是 App 問題 |
| `entry-add` | 淺深已看（flutter#758 主機渲染） | 已處理（#547） | D12 | 改成底部視窗，蓋住底部分頁列；標題寫出要新增幾個，✕ 在左、✓ 在右 |
| `entry-add-with-custom` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 標題把填好的自訂停留點算進去，搜尋分頁寫明它也會一起加入，可以編輯或清除 |
| `entry-add-custom-incomplete` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 自訂只填一半時 ✓ 不能按，寫出還缺什麼，可以繼續填寫或清除 |
| `entry-add-partly-failed` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 只加入一部分時，上方寫出哪一個沒有加入並提供「重試」，沒加入的仍勾選 |
| `entry-add-custom` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 選了地址候選後圖釘移過去，下方寫出地點與座標，另有四個方向按鈕 |
| `entry-add-address-candidates` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 候選列在地址欄正下方；還沒選位置時 ✓ 不能按 |
| `entry-add-address-missing` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 找不到地址時說明原因，並提示可以直接拖動地圖 |
| `ax-entry-add-custom-2x` | 淺深已看（flutter#758 主機渲染） | 未見明顯問題 | — | 標籤與值上下排、說明與座標換行，沒有截斷 |
| `entry-copy` | 淺深已看（flutter#757 主機渲染） | 已處理（#547） | D12 | 分段切到複製：可以選目前這天，時段選晚餐，右側文字膠囊「複製」 |
| `entry-edit` | 淺深已看（flutter#756 主機渲染） | 已處理（#547） | D12 | 改成底部視窗：開始、結束、停留（自動算出）、說明、地點、刪除依序排列，✕ 在左、✓ 在右 |
| `entry-edit-time` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 時間在欄位正下方展開，下面的內容往下推 |
| `entry-edit-invalid-time` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 結束早於開始時，欄位下方紅字說明，停留顯示「—」，✓ 不能按 |
| `entry-edit-discard-menu` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 有修改時按 ✕，原位出現「捨棄變更」 |
| `entry-edit-delete-confirm` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 刪除前確認，寫出地點名稱與不能復原 |
| `ax-entry-edit-2x` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 標籤與值上下排，沒有截斷 |
| `entry-move` | 淺深已看（flutter#757 主機渲染） | 已處理（#547） | D12 | 每天一列寫出日期、停留點數與里程；目前這天變淡不能選，沒選日期時「移動」不能按 |
| `entry-move-custom` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 選自訂時間後多出開始與結束，帶入原本的時間，在欄位下方展開 |
| `entry-move-failed` | 淺深已看（flutter#757 主機渲染） | 未見明顯問題 | — | 移動失敗時上方說明，選好的日期與時段還在 |
| `ax-entry-move-2x` | 淺深已看（flutter#757 主機渲染） | 未見明顯問題 | — | 分段改上下排，「目前這天」換行，沒有截斷 |
| `entry-pois` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 標題「管理地點」置中，＋ 在右；正選與備選各一張卡片，備選可直接「設為正選」 |
| `entry-pois-menu` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 備選的「⋯」：編輯地點資訊、上移、下移、移除備選；第一個不能上移 |
| `entry-swap` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 寫出目前的地點與「時間不變」；選了一個結果後 ✓ 才能按 |
| `entry-swap-failed` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 換景點失敗時上方說明並可重試，選好的地點還勾著 |
| `entry-swap-custom` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 自訂用地址找位置，拖動地圖微調，不必填經緯度 |
| `ax-entry-pois-2x` | 淺深已看（flutter#756 主機渲染） | 未見明顯問題 | — | 「設為正選」與「⋯」換到下一行，沒有截斷 |
| `explore-empty-results` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 這個地區沒有推薦時說明，並提供建議關鍵字 |
| `explore-search-failed` | 淺深已看（flutter#764 主機渲染） | 已處理（#574 第一批） | G6 | 推薦載入失敗時依原因說明，可以重新搜尋 |
| `explore` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 打開就有「推薦景點」，搜尋欄留空；沒有下一頁時寫出已顯示全部幾筆 |
| `explore-search-results` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 送出搜尋後標題改為「搜尋結果」 |
| `explore-load-more` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 還有下一頁時清單最後是「載入更多」 |
| `explore-load-more-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 已載入的結果還在，說明原因並可重試；按鈕沒有被底部分頁列蓋住 |
| `explore-search-no-results` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 寫出關鍵字，可以回到推薦 |
| `explore-search-failed-keeps-results` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 上方說明失敗原因並可重新搜尋，先前的推薦還在 |
| `explore-quota-exhausted` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 寫出額度用完與恢復日期 |
| `favorites-load-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `favorites` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 手機右上「＋、篩選、…」；小標寫目前排序與數量；列尾「⋯」取代愛心 |
| `global-map-empty` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `global-map-load-failed` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `global-map` | 淺深已看（#731 模擬器重拍） | 無法判讀 | — | 背景是測試用地圖 fixture，不能當地圖畫面的證據 |
| `expense` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 首頁：標題列左側行程膠囊、右側「＋」與「⋯」同一群組、帳號；還沒有支出時不顯示結算卡，只有說明與「記支出」 |
| `expense-empty` | 淺深已看（#1853 新增；#715、#731 模擬器重拍） | 未見明顯問題 | — | 沒有行程時的空狀態與「新增行程」 |
| `expense-load-failed` | 淺深已看（#1853 新增；#715、#731 模擬器重拍） | 未見明顯問題 | — | 行程清單載入失敗與「重試」 |
| `expense-viewer` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 檢視成員：上方說明只能看，標題列沒有「＋」，轉帳沒有「記還款」，帳本列沒有「⋯」 |
| `expense-ledger` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 「已結清」hero、「目前沒有需要的轉帳」、依日期分組的帳本列（名稱、付款人與分攤、金額、你的份／你借出、列上「⋯」） |
| `expense-needs-online` | 淺深已看（#1855 新增；#715、#731 模擬器重拍） | 未見明顯問題 | — | 從沒在線上打開過分帳，離線時的「需要先連線一次」與重試 |
| `expense-add` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 記支出單頁底部視窗：幣別在金額左邊、金額大字置中；名稱、分類、付款人、日期、分攤與備註；✕ 在左、✓ 在右，沒填金額時 ✓ 停用 |
| `expense-detail` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 支出明細：hero 放分類、日期、名稱與金額；付款人、每人分攤、誰記錄與最後誰修改；「複製一筆」與紅字「刪除支出」各自一組 |
| `expense-add-currency-load-failed` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 記支出時幣別清單載入失敗：紅底提示「暫時以幣別代碼顯示」與「重試」，幣別按鈕顯示代碼 |
| `expense-members` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 右上「＋」新增；每列寫出是不是行程成員與預設份數 |
| `expense-member-edit` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | ✕ 與 ✓ 視窗：名稱、對應帳號、新支出預設包含、預設份數；已出現在支出裡時「刪除這位成員」停用並說明原因；開關的觸控區 60×40 已登記為已知違規 |
| `expense-summary` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | hero 分幣別列應付／應收；跟你有關的轉帳寫成「付給小美」「小美付給你」，每筆有「記還款」；下方帳本 |
| `expense-settlement` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 結算「分開」：每個幣別一張卡片，每人已付、應付與淨額；建議轉帳、還款紀錄與「幣別與匯率」各自一組 |
| `expense-settlement-combined` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 結算「合併」：換成新台幣後每人的淨額，附註寫合併成哪個幣別；建議轉帳另成一組 |
| `expense-settlement-missing-rates` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 合併但缺匯率：最上方說明缺哪個幣別並提供「填匯率」 |
| `expense-settlement-settled` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 全部還清：「已結清」與筆數，下方還款紀錄 |
| `expense-repayment-add` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 記還款底部視窗：從建議轉帳帶入付錢與收錢的人、金額、幣別、日期、備註 |
| `sync-conflict-expense` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 每筆衝突一組單選，沒有預選；被拒絕的列出原因、「修正…」與「捨棄這筆」；下方寫已選幾筆 |
| `expense-add-discard-menu` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 改過後按 ✕，從 ✕ 展開紅字「捨棄變更」 |
| `expense-add-date` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 月曆在日期列下方展開，選到的日期有實心圓 |
| `expense-add-split-equal` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 均分：每人一列與金額，下方寫每人多少 |
| `expense-add-split-exact` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 金額：還沒分完時紅字寫還差多少，✓ 停用 |
| `expense-add-split-percent` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 比例：名字下方是換算的金額，右側填百分比 |
| `expense-add-split-shares` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 份數：右側加減份數，下方寫共幾份 |
| `expense-delete-confirm` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 從底部詢問，標題寫出支出名稱，說明結算會跟著更新 |
| `expense-repayment-edit` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 從還款紀錄點進來修正，欄位與記還款相同 |
| `expense-rates` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 結算幣別用選單，其他幣別各一列匯率 |
| `ax-expense-2x` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 金額換行、統計格上下排，沒有截斷 |
| `ax-expense-add-2x` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 幣別在金額上方，標題與值上下排，沒有截斷 |
| `ax-settlement-2x` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 分段控制上下排，淨額移到說明下方，沒有截斷 |
| `invite-load-failed` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | G6 | 有重試與「暫不加入」；淺色橫幅是高彩度鮭紅，與深色的深紅風格落差大 |
| `invite-logged-out` | 淺深已看（#740 模擬器重拍） | 符合 | F | 主要動作「註冊並加入」、次要「登入並加入」層級清楚 |
| `invite-signed-in` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `invite-wrong-account-pending` | 淺深已看（#740 模擬器重拍） | 符合 | G2、G3、G4 | alert／action sheet 結構、取消在 leading、破壞性動作用紅字，目視符合 |
| `invite-wrong-account` | 淺深已看（#740 模擬器重拍） | 符合 | G6 | 邀請帳號與目前帳號並列，動作是「切換帳號」 |
| `oauth-consent-invalid` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | D3 | 路由解析失敗與深連結的終點，沒有上一頁；有明確出口「返回行程列表」，且 `InvalidLinkScreen` 是既有測試登記的 publicException（#544 查過不改） |
| `offline-banner-network` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `offline-banner-pending` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `public-share-signed-in` | 淺深已看（#740 模擬器重拍） | 符合 | E | 登入後主動作文字改為「複製到我的行程」 |
| `public-share` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `share-create-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 失敗原因與重試在表單上方，輸入保留 |
| `share-created-card` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 同一個視窗換成完成畫面：連結只顯示一次，可複製、分享、顯示 QR code |
| `share-custom-expiry-missing` | 淺深已看（flutter#764 主機渲染） | 符合 | F5、G | 就地錯誤「請選擇到期日」，建立鈕停用 |
| `share-list-load-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G6 | 有就地錯誤與「重試」；錯誤文字約 12pt，偏小 |
| `share-manage` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 左上 ‹、右上「＋」；還沒有連結時說明用途並放「建立連結」 |
| `trip-audit-empty` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-audit-load-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-audit` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 依日期分組，項目都有中文名稱，空值寫「空白」 |
| `trip-create` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 還沒選目的地時 ✓ 不能按；日期卡片下多一列「旅伴：建立後再邀請」 |
| `trip-delete-confirm` | 淺深已看（#731 模擬器重拍） | 符合 | G2、G3、G4 | alert／action sheet 結構、取消在 leading、破壞性動作用紅字，目視符合 |
| `trip-edit-load-failed` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-edit-save-failed` | 淺深已看（flutter#754 主機渲染） | 符合 | G5、G6 | 改名稱後離開欄位送出失敗：輸入保留，錯誤與「重試」在欄位正下方 |
| `trip-edit-finish-blocked-confirm` | 淺深已看（flutter#754 主機渲染） | 符合 | G5、G6、D12 | 送出失敗後按 ✓ 被攔截：alert 點名「行程名稱」，左「重試」右紅色「放棄變更」 |
| `trip-edit` | 淺深已看（flutter#754 主機渲染） | 符合 | D10、G5 | 標題列只有右側 ✓；依序是名稱與目的地、日期、天數，每天寫出日期、停留點數與距離，刪除收進「⋯」 |
| `trip-health-findings` | 淺深已看（重拍；#740 模擬器重拍） | 符合 | 版面 | 重拍後兩張建議卡同寬（#544 A7 已修） |
| `trip-health-load-failed` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-health-not-run` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-map-route-failed` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G6、G7 | 重拍後出現「部分路線無法載入」與「重試」，就近顯示在地圖上方、不擋地圖。背景仍是測試用地圖 fixture，玻璃元件對比不能下結論。原本沒失敗畫面是因為 fixture 每天只有一個有座標的停留點，湊不出相鄰兩點，根本不會抓路線 |
| `trip-create-destinations` | 淺深已看（flutter#753、#754 主機渲染） | 未見明顯問題 | — | 從目的地列推入同一個視窗：左上 ‹、標題置中，已選與常用地區分組，選中的打勾 |
| `trip-create-currencies` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 預設幣別、本國幣別、可以使用的幣別分成三張卡片，幣別寫成「日圓 JPY」 |
| `trip-create-discard-menu` | 淺深已看（flutter#753、#754 主機渲染） | 未見明顯問題 | — | 有輸入時按 ✕，從按鈕位置展開一項紅字「捨棄變更」，底下的輸入還在 |
| `trip-create-submitting` | 淺深已看（flutter#753、#754 主機渲染） | 未見明顯問題 | — | ✓ 換成進度圈、✕ 變淡，欄位全部停用 |
| `trip-create-flexible` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 月份用選單、天數用加減，和旅伴列都在同一個視窗 |
| `trip-edit-days` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 沒有距離資料的那天只寫停留點數，不寫 0；缺少的日期可以「補上」 |
| `trip-edit-shift-preview` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 選了新日期後列出每天的新舊日期，按「套用新日期」才平移 |
| `trip-edit-publish-confirm` | 淺深已看（flutter#754 主機渲染） | 未見明顯問題 | — | 開啟公開前的確認框寫明訂位資訊、備註與緊急聯絡人都看得到；取消在左、「公開」在右 |
| `trip-stop-expanded` | 淺深已看（flutter#760 主機渲染） | 未見明顯問題 | — | 展開的內容都在同一張卡片裡：營業時間、備註、地圖鈕、訂位、備選；序號對齊名稱那一列 |
| `trip-stop-note-failed` | 淺深已看（flutter#760 主機渲染） | 未見明顯問題 | — | 存不了時輸入還在，紅字說明，可重試或放棄修改 |
| `trip-stop-time-edit` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 時間在卡片裡就地展開滾輪，不必先展開停留點；完成在右下 |
| `trip-stop-viewer` | 淺深已看（flutter#760 主機渲染） | 未見明顯問題 | — | 檢視成員：時間沒有底線、沒有「⋯」與設為正選，仍可展開看細節 |
| `trip-menu` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 上排分享、共編、健檢；下面依編輯、輸出、歸檔分組，沒有刪除 |
| `trip-menu-viewer` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 檢視成員：沒有分享、編輯類、異動紀錄與歸檔，空的組連分組線一起拿掉 |
| `trip-card-menu` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 與行程詳情相同，最後多一組紅字「刪除行程」 |
| `trip-card-hold` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 長按只列常用的幾項，從同一個位置展開 |
| `trip-stop-menu` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 調整順序那組沒有圖示，其他組都有；第一個停留點的「上移一格」變淡 |
| `trip-stop-hold` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 長按只列在地圖開啟、編輯、移到其他天與刪除 |
| `trip-sort` | 淺深已看（flutter#761 主機渲染） | 未見明顯問題 | — | 每一天一起進入排序，列上只有把手，沒有「⋯」與交通段 |
| `trip-switcher` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 左上 ✕；行程放在圓角卡片，目前行程在最前並有勾號，每列有「我的／共編」 |
| `trips-list-searching` | 淺深已看（flutter#755 主機渲染） | 未見明顯問題 | — | 聚焦時右側出現 ✕，有文字才有清除鈕；清單只剩符合的行程，分段篩選不變 |
| `trip-map-type-menu` | 淺深已看（#762 主機渲染） | 無法判讀 | C1 | 選單列出路線圖、衛星、混合，衛星有勾號；從樣式鈕展開。背景是測試用地圖 fixture，真實圖磚上的清楚程度不能下結論 |
| `trip-map` | 淺深已看（#731 模擬器重拍） | 無法判讀 | C1 | 玻璃元件疊在「Google Map fixture」純色底上；量得 2.07～2.74:1，但真實地圖底色不同，不能作結論 |
| `trip-notes` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 五類方塊各有圖示、數量、類名與第一筆名稱；下方是可複製的 Bot 指令 |
| `trip-notes-flights` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 每列是航班編號、出發時間與艙等，兩筆以上有排序把手；Bot 寫入的附來源 |
| `trip-notes-lodgings` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 名稱、入住到退房與晚數 |
| `trip-notes-reservations` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 名稱、時間與人數 |
| `trip-notes-pretrip` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 標題與內容前兩行，不顯示分類；仍由 Bot 維護的有標籤 |
| `trip-notes-emergency` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 類型與電話，右側可直接撥打 |
| `trip-notes-empty` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 說明可以記什麼，並有新增按鈕 |
| `trip-notes-viewer` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 檢視成員直接看到所有有填的欄位，沒有新增、排序與編輯 |
| `trip-print` | 淺深已看（#740 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trip-timeline` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trips-list-empty` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trips-list-load-failed` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `trips-list` | 淺深已看（#731 模擬器重拍） | 未見明顯問題 | — | 目視未發現與檢查表衝突之處；僅看圖，未量字級與對比 |
| `create-trip-date-picker` | 淺深已看（#740、#744 模擬器重拍；flutter#754 主機渲染） | 已處理（#574 第一批） | D、版面 | **已處理（#574 A16）**：彈出層不再寫死 410pt，高度跟著月曆（6 週最多），文字放大時可捲動；重拍後 11 月的最後一週（29、30）完整可見，6 週月份（2026/8）由 widget test 驗證；月份列與星期列之間的空白、「取消」與打勾鈕的左右距離已修正（#744） |
| `note-edit-sheet` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 新增航班：航空公司與編號至少填一個才能加入，左 ✕ 右 ✓ |
| `note-edit-lodgings` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 編輯住宿：入住與退房分開，刪除在最下方 |
| `note-edit-reservations` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 編輯預訂：類型是選單，時間、細節與備註分組 |
| `note-edit-pretrip` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 編輯行前須知：沒有分類；原本由 Bot 寫入的可交還維護 |
| `note-edit-emergency` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 編輯緊急聯絡：類型、名稱、關係與聯絡方式 |
| `note-edit-discard-menu` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 有未儲存內容時按 ✕，從按鈕旁展開「捨棄變更」 |
| `note-edit-failed` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | — | 存不了時輸入還在，紅底橫幅說明原因，✓ 可再按 |
| `note-edit-date-picker` | 淺深已看（flutter#763 主機渲染） | 未見明顯問題 | D | 月曆在日期欄位下方展開，不另開視窗 |
| `note-edit-time-picker` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D | 滾輪在時間欄位下方展開；已填的值旁邊有清除鈕 |
| `favorites-filter-sheet` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D12 | ✕ 與 ✓ 視窗：類型用標籤、地區用勾選清單並附數量，另有「重設」 |
| `favorites-selecting` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | — | 標題列是「全選」與 ✓，分頁列換成「已選 1 個」與紅字「移除」 |
| `favorites-remove-confirm` | 淺深已看（flutter#764 主機渲染） | 張力 | G4、C1 | 破壞性確認（alert），標題說清楚是哪個收藏、「保留」是取消、「移除」是紅色；淺色紅字 3.14:1 屬 T2（#551 待處理） |
| `share-revoke-confirm` | 淺深已看（flutter#764 主機渲染） | 張力 | G4、C1 | 選單觸發的破壞性確認（action sheet）：標題講明是哪個連結、說明「立即失效且無法復原」、「撤銷」紅字、「取消」獨立在下方；淺色紅字屬 T2（#551） |
| `collab-remove-member-confirm` | 淺深已看（flutter#764 主機渲染） | 張力 | G4、C1 | 同上，移除共編成員；標題帶成員 Email，後果寫得清楚；紅字屬 T2（#551） |
| `collab-revoke-invite-confirm` | 淺深已看（flutter#764 主機渲染） | 張力 | G4、C1 | 邀請列的直接按鈕觸發，依規則用 alert 而非 action sheet；「撤銷」紅字比其他確認框更偏橘，對比與一致性屬 T2（#551） |
| `timeline-delete-entry-confirm` | 淺深已看（#731 模擬器重拍） | 張力 | G4、C1 | 時間軸「刪除停留點」的 action sheet，說明寫出會重算交通時間與不可復原；紅字屬 T2（#551）。畫面上方日期條壓在 Day 1 標題上是點選單前的自動捲動造成的狀態，不是靜止畫面，未判定為缺陷 |
| `account-session-revoke-confirm` | 淺深已看（flutter#764 主機渲染） | 張力 | G4、C1 | 裝置詳情的「登出此裝置」是實心深紅鈕，確認框的「登出」卻是另一個偏橘的紅；兩個紅並存，屬 T2（#551） |
| `developer-app-delete-confirm` | 淺深已看（flutter#764 主機渲染） | 疑慮 | D、版面 | 確認框本身合規（標題、後果、取消）；但**場景裡編輯頁捲到底，「停用應用程式」鈕仍有一半在螢幕外**（中心點 y=894、螢幕高 874，點不到，是用 onPressed 觸發才拍到），記為 A19，待真機確認是否真的被切掉 |
| `note-delete-confirm` | 淺深已看（flutter#763 主機渲染） | 張力 | G4、C1 | 左滑刪除後的確認框，標題與說明點名那筆航班；也可從編輯視窗最下方刪除。紅字屬 T2（#551） |
| `entry-alternate-remove-confirm` | 淺深已看（flutter#756 主機渲染） | 張力 | G4、C1 | 移除備選景點的確認框；紅字屬 T2（#551） |
| `poi-info-edit-sheet` | 淺深已看（flutter#756 主機渲染） | 已處理（#574 第一批） | F1 | 在同一個視窗內推入的下一步：分類、訂位資訊與備註，沒改動時 ✓ 不能按 |
| `entry-edit-sheet` | 淺深已看（flutter#756 主機渲染） | 已處理（#574 第一批） | F1 | 從時間軸選單打開的同一個視窗，底下仍是時間軸 |
| `travel-edit-sheet` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | — | 起訖名稱、距離與時間在最上面，每種方式有圖示、文字與打勾 |
| `travel-edit-manual` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | — | 打開手動填寫後出現分鐘欄位與恢復自動計算 |
| `travel-edit-other` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | — | 自填名稱；分鐘超出範圍時紅字說明 |
| `travel-edit-discard-menu` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | — | 有未儲存內容時按 ✕，從按鈕旁展開「捨棄變更」 |
| `travel-edit-failed` | 淺深已看（flutter#759 主機渲染） | 未見明顯問題 | — | 存不了時選擇還在，紅底橫幅說明原因 |
| `share-edit-sheet` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | F1 | ✕ 與 ✓ 視窗：名稱、公開區塊、有效期限、匿名分享；沒有變更時 ✓ 停用 |
| `explore-custom-region-sheet` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | F1 | ✕ 與 ✓ 視窗，單一欄位用共用表單列，下方說明用途 |
| `favorites-removed-notice` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G7 | 移除成功的頂部通知橫幅（淺色為黑底白字、深色為白底黑字），蓋住標題列約 2.5 秒 |
| `account-delete-preview-failed` | 淺深已看（flutter#764 主機渲染） | 符合 | G2、G6 | alert 說明失敗原因（「伺服器暫時無法處理，請稍後再試」）加單一「好」；標題簡短具體 |
| `sync-conflict-sheet` | 淺深已看（flutter#763 主機渲染） | 已處理（#574 第二批） | F、D12 | 一筆衝突：你的與對方的各一列，右上 ✓「完成」 |
| `sync-conflict-sheet-many` | 淺深已看（flutter#763 主機渲染） | 已處理（#574 第二批） | F、D12 | 五筆衝突：選到的列有勾，下方寫已選幾筆 |
| `add-to-trip-time-conflict-alert` | 淺深已看（flutter#764 主機渲染） | 已處理（#574 第二批） | G2、G3 | **已處理（#574 A21）**：說明改成「10:30-11:30 已有「首里城」，請改選其他時間。」，時段併入句首、不用全形括號；重拍淺深已看，末行「其他時間。」五個字，非孤字。原觀察：標題「時段衝突」、說明點名衝突的「首里城」與時段、單一「知道了」，結構符合；但說明折行把全形括號單獨起行、末行剩孤字「試。」，記為 A21（低）。場景的行程、第 1 天、10:00–11:00 是畫面預設值，不是逐步選取 |
| `trip-edit-delete-day-confirm` | 淺深已看（flutter#754 主機渲染） | 符合 | G2、G3、G4 | 從「⋯」選「刪除 Day 1」：說明寫出日期與停留點數、不可復原、後續編號往前遞補；取消在左、紅字「刪除 Day 1」在右 |
| `entry-edit-sheet-remote-conflict` | 淺深已看（flutter#756 主機渲染） | 已處理（#574 第二批） | F、G2 | 頂部紅底橫幅點名「協作者也修改了說明」；對方改的起始時間已採用，自己的說明還在 |
| `entry-edit-overwrite-confirm` | 淺深已看（flutter#756 主機渲染） | 張力 | G2、G4、C1 | 「保留你的版本？」確認框：取消「繼續編輯」在左、紅字「保留我的版本」在右；紅字屬 T2（#551） |
| `note-edit-overwrite-confirm` | 淺深已看（flutter#763 主機渲染） | 已處理（#574 第二批） | G2、G3 | 與停留點、交通共用確認框，說明點名雙方都改到的欄位；背景草稿保留 |
| `travel-edit-overwrite-confirm` | 淺深已看（flutter#759 主機渲染） | 已處理（#574 第二批） | G2、G3 | 與停留點、筆記共用確認框；背景草稿保留 |
| `bot-connect-method` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D、E | 選擇連線方式：左上關閉，「用 Tripline 帳號登入」「用存取權杖」兩列各有說明，列尾 chevron 表示會往下一層 |
| `bot-connect-oauth` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D、E、F | 用 Tripline 帳號登入：網址可一鍵複製，另有「複製給你的 Bot 看」；右上打勾鈕完成 |
| `bot-connect-scopes` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | F | 第 1 步，共 4 步：預設只開「查看行程」，其餘關閉；下方有角色交集說明 |
| `bot-connect-trip-range` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | F | 第 2 步，共 4 步：全部行程／指定行程互斥勾選，標題顯示已選數量；行程列顯示行程標題（#744） |
| `bot-connect-name-expiry` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | F | 第 3 步，共 4 步：重新建立帶入原名稱與原有效天數；到期日用勾選清單，自訂日期就地展開月曆；右上 ✓ 建立 |
| `bot-connect-limit-reached` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G6 | 達 10 組上限：持續性紅底錯誤寫出原因與下一步，輸入保留 |
| `bot-connect-done` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | D10、F | 完成頁：網址與存取權杖各自可複製，權杖標示「只會顯示這一次」；另有「複製給你的 Bot 看」；右上打勾鈕完成 |
| `bot-connect-rebuild-revoke-confirm` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G2、G4 | 重新建立後按完成：alert 點名舊權杖、寫明立即失去存取權、工具裡的設定失效、無法復原；「先保留」在左、「撤銷」破壞性紅字在右 |
| `bot-connect-discard-confirm` | 淺深已看（flutter#764 主機渲染） | 未見明顯問題 | G2、G4 | 已填資料按 ✕：「放棄這次設定？」，「繼續設定」在左、「放棄」破壞性紅字在右 |

## 沒做的事

- B2 只做了目視：沒有量實際字級倍率，也沒檢查系統「更大字體」在真機上的上限（模擬器以 textScale 2.0、3.0 模擬）。
- 沒有量字級（B1）。對比與可點擊元素標籤另用 Flutter 內建 guideline 掃過，結果在[修改清單](2026-11-04-hig-fix-list.md)「補掃」一節，本表的「符合」「未見明顯問題」是**目視**結論，沒有被該補掃推翻或確認；兩者有出入處（例如分頁列選中標籤 4.39:1）以補掃為準。沒有檢查 Increase Contrast、Reduce Motion，也沒用 VoiceOver 實際走過。
- 目視判讀有主觀成分，上表「符合」是我看圖的結論，沒有第二人複核。
- 場景是 mock 資料與測試用地圖，真實畫面（含真實地圖、鍵盤、系統 alert）需真機驗證。
