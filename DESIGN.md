# Tripline Flutter iOS HIG 規範

> 狀態：Accepted
>
> 更新：2026-12-24
>
> 適用：iOS、Android、iPhone、iPad 與 Android tablet
> 決策背景：[ADR-0009 全平台採用 iOS HIG，導覽配置由可用寬度決定](docs/adr/0009-universal-ios-hig-width-driven-layout.md)

根目錄的 `/DESIGN.md` 是 Tripline App UI／UX 的規範來源。較早的設計 session、spec 與 plan 已隨舊工作流文件一併歸檔，只在 git history 保留決策脈絡；難以逆轉的決策另記於 [`docs/adr/`](docs/adr)。實作尚未完成的項目是 migration target，不得以現況反向修改本規範。

## 1. 規範標記

- **HIG 必須**：Tripline 將明確的平台慣例、系統設定與 accessibility 要求視為 release blocker。
- **HIG 建議**：Apple 建議且 Tripline 採用的預設；偏離時必須補一筆 Tripline 決策與理由。
- **Tripline 決策**：HIG 沒有指定唯一答案，由產品選定且必須維持一致的行為。

HIG 是設計指引，不是逐像素的認證規格。本文件使用「HIG 必須」代表 Tripline 的內部強制等級，不表示 Apple 原文全部使用 must。

引用歸屬逐節核對見 [2026-09-25 Apple HIG 研究的 #388 核對](docs/research/2026-09-25-apple-hig-review.md)：Apple 建議、商店條款、Tripline 規則、推論與待驗證分開記錄；本文件既有產品 gate 不因來源分類而放寬。

## 2. 平台與相容基準

- **Tripline 決策**：iOS 與 Android 使用同一套 iOS 27 system-app 視覺與互動，不另外建立 Material 版本。
- **Tripline 決策**：最低 iOS 版本維持 16.0。iOS 16–25 與 Android 使用共用 Flutter 元件模擬 iOS 27 的層級、材質與降級行為。
- **HIG 必須**：layout 依 compact／regular width 自適應，不把 iPhone 畫面等比例拉寬成 tablet 畫面。
- **HIG 必須**：支援直向、橫向、safe area、鍵盤、pointer、外接鍵盤與 iPad multitasking。
- **HIG 必須**：使用系統字體、Dynamic Type、動態系統色與系統 accessibility 設定。

## 3. 頂層資訊架構

### 3.1 Root tabs

iPhone 固定五個 root tabs（[ADR-0022](docs/adr/0022-five-root-tabs-with-expense.md)）：

| 順序 | 標籤 | SF Symbol | Selected |
|---:|---|---|---|
| 1 | 行程 | `suitcase` | `suitcase.fill` |
| 2 | 地圖 | `map` | `map.fill` |
| 3 | 分帳 | `arrow.right.arrow.left.circle.fill` | `arrow.right.arrow.left.circle.fill` |
| 4 | 收藏 | `heart` | `heart.fill` |
| 5 | Bot | 機器人（Material `smart_toy`） | 機器人（Material `smart_toy`） |

- **HIG 必須**：tab bar 只負責頂層導覽，不放搜尋、輸入、POI、建立或其他動作。
- **HIG 必須**：五個 tab 永遠存在，不因載入、空狀態、權限或目前頁面隱藏、停用或換位置。
- **Tripline 決策**：分帳 tab 與地圖一樣依目前行程顯示；在分帳換行程後，行程與地圖 tab 停在同一趟。沒有行程時顯示建立行程的引導。
- **Tripline 決策**：分帳首頁上方是「我的收支」（各幣別分開的應收／應付，有結算幣別且匯率齊全時附合併約略值），接著「跟你有關的轉帳」（每筆「記還款」），最後是帳本；不是分帳成員的人看總支出與全部建議轉帳；不能寫的人沒有「記還款」；還沒有支出時不顯示結算卡。標題列是行程下拉與「＋、⋯」，記一筆還款、結算、分帳成員、幣別與匯率放「⋯」。結算是詳情頁，分段控制「分開／合併」，每個幣別或合併結果一張卡片，缺匯率時說明缺哪些、可寫的人從「填匯率」打開「幣別與匯率」視窗；還款紀錄點了可以修正；全部還清時顯示已結清。結算一律在本機算，包含尚未送出的支出與還款（trip-planner#1856、flutter#763）。
- **Tripline 決策（2026-12-24 #773）**：iPad 的帳本是表格，手機維持依日期分組的清單。欄位依序是日期、名稱（附分類、「尚未同步」或「同步衝突」）、付款人、分攤、金額、你的份，順序與 Web 相同；金額與你的份靠右、數字等寬，各列用自己的幣別，不加總。欄寬依文字量測，放不下時先收起日期與分攤，四欄仍放不下（大字級）就改回清單，不左右捲動也不裁字。點一列在右欄開明細並標示選取，長按出「編輯、複製一筆、刪除」，左滑刪除。讀屏每列念成一句，收起的日期與分攤也念。
- **HIG 必須**：使用單字 label 與 SF Symbols；selected 使用可用的 filled variant。
- **HIG 必須**：切換 tab 時保留各 branch 的 Navigation Stack、Day、篩選與捲動位置。
- **Tripline 決策**：再次點擊目前 tab 時，詳情頁回到該 branch 根畫面；已在根畫面時捲回頂端。不得清除搜尋條件或重新載入資料。
- **HIG 建議**：成功切換時使用輕量 selection haptic。
- **Tripline 決策**：root tab 的選取指示、幾何與動畫由 Liquid Glass 1.29.0 公開元件提供；不再限制 70% 膠囊、負 expansion 或自畫 activeIcon。選中膠囊是不透明的淡柔褐 `primaryContainer`，地圖上也一樣（#767），字符與標籤是 tint，選中標籤對底 ≥4.5（2026-12-22 owner 決定，對齊原型與 Web；ADR-0004 第 1 節修訂）。
- **HIG 必須**：放大文字仍完整可讀且每個 tab 至少 44×44pt；必要時以公開 barHeight 增加高度，並同步 compact 底部內容／accessory 留白。
- **Tripline 決策**：標籤字級封頂 1.35 倍（T3）；字級被封頂時，長按 tab 出現放大提示（Large Content Viewer），放開時切到該 tab。
- **Tripline 決策**：套件尚未接通的鍵盤與讀屏啟用由薄轉接保留，每次動作只切換一次；轉接區不攔截指標，不取代套件點選或拖曳。

### 3.2 iPad 與 regular width

- **Tripline 決策（2026-12-24，[ADR-0023](docs/adr/0023-shared-look-with-web.md)）**：regular width 使用側欄、主區、右欄，沒有頂部 tab bar；規則見 §4.3「版面」。
- **HIG 必須**：深層行程結構使用 split view；sidebar、內容清單與 detail 各自保留選取狀態。
- **Tripline 決策**：Android tablet 依相同 width 規則呈現 iPad 型態，而不是 Android navigation rail。
- **HIG 必須**：compact resize 時回到 iPhone tab bar，內容與選取不得遺失。

參考：[Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)、[Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)。

## 4. Header 與 toolbar

### 4.1 共通結構

```text
[返回／取消]      [Inline Title]      [主要動作 …] [帳號]
[目前行程名稱⌄]                       [＋ …] [帳號]
```

- **Tripline 決策（2026-12-22 #716，取代 #1885 的大標題）**：主分頁（行程一覽、分帳、收藏、Bot）沒有可見的頁面標題，捲動後也不出現置中標題；頁面名稱由標題列的 `pageName` 提供給讀屏（heading），畫面上由 tab bar 表達目前在哪一頁。行程頁以品牌 hero 當頁面標題（anchored），hero 捲到標題列底下後才出現 inline 標題，內容太短捲不到時標題列也不重複顯示；路由畫面維持 inline。標題列由 `TpRootScaffold`／`TpAppBar` 自繪，不使用 `CupertinoNavigationBar`（見 [ADR-0001](docs/adr/0001-keep-liquid-glass-over-native-cupertino.md)）。
- **Tripline 決策（2026-12-22 #716）**：主分頁右上統一是「新增＋選單」一顆玻璃膠囊（`TpToolbarActionGroup`），左「＋」、右「…」或篩選，帳號鈕獨立一顆在最右：行程一覽是「＋、…」，分帳是「＋、…」，收藏在手機是「＋、篩選、…」、寬螢幕是「＋、…」（篩選改用清單上方的標籤）。「＋」是玻璃上的圖示，不用實心柔褐；選單裡不再重複「新增」。窄螢幕與最大字級也不折疊。沒有新增權限（分帳唯讀）時只留「…」一顆，不套群組。
- **HIG 必須**：返回、關閉或取消位於 leading；頁面動作與帳號位於 trailing。
- **Tripline 決策**：每個 App 內容頁右上角固定顯示 `person.crop.circle`，不顯示照片、姓名縮寫或自訂頭像。
- **Tripline 決策（#767，取代媒體暗化）**：地圖上的帳號、定位、日期選擇器、行程下拉與底部景點膠囊都用同一份導覽玻璃（`ColorScheme.glass`，淺色 90%、深色 93% 的卡片色系），前景用 `onSurface`／`onSurfaceVariant`，跟著 App 深淺，不再一律深底白字。選中 Day 是不透明的 `primaryContainer` 與 `primary` 前景。文字與圖示對白、黑圖磚的實際合成背景都 ≥4.5:1。提高對比／降低透明度各自改用不透明的卡片色（ADR-0004）。
- **Tripline 決策（2026-12-22 #729）**：要自訂顏色的進度圈一律用 `TpActivityIndicator`（iOS 的 adaptive 進度圈只吃 `backgroundColor`，不理 `valueColor`）。工具列按鈕忙碌時用 `busy` 顯示前景色進度圈並停用，不走套件停用態的 50% 淡化；要宣告進度時給 `busyLabel`（live region），不把 `Semantics` 包在按鈕子元件裡，套件會排除子元件語意（#734）。進度圈對實際合成底色 ≥3:1，由 `test/ui/tp_activity_indicator_test.dart` 守門。
- **Tripline 決策**：Account sheet 本身、登入／註冊流程與系統 modal 不重複顯示帳號 icon。
- **HIG 必須**：帳號 icon 的可點區至少 44×44pt，VoiceOver label 為「帳號」。
- **Tripline 決策**：帳號左側最多直接顯示一個當頁主要動作，與 system `…` menu 收在同一顆膠囊；其他動作進入 `…` menu。
- **Tripline 決策（2026-12-21 #1877，推翻 #1559 的「完成顯示文字」）**：表單／sheet 頂列語意是「完成」的確認動作畫成主色打勾圖示（`TpToolbarDoneButton`，44pt、讀作「完成」、停用時語意停用）；`取消`、`儲存`、`加入`、`建立`改用 ✕ 與 ✓（2026-12-24，§4.3）；`移動`、`複製`等沒有通用符號的動作維持文字。鍵盤上方工具列的「完成」是收鍵盤，維持文字。日標籤一律 `Day N`（首字大寫，不轉全大寫、不加寬字距、不補零）。（[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)，2025-12-16："Prefer simple, recognizable symbols for items instead of text, except for actions like edit that aren't well-represented by symbols."）
- **Tripline 決策（#692）**：標題列的文字按鈕與底部分頁共用字級封頂 1.35 倍（T3，`TpCappedLabel`）；字級被封頂時，長按標題列按鈕出現同一個放大提示（`TpLargeContentViewer`），在按鈕範圍內放開才執行。sheet 標題夾在兩側按鈕之間，放不下時以省略號截斷，不得與按鈕重疊。
- **HIG 必須**：disabled action 保留位置並降低強調，不造成 toolbar 跳動。
- **Tripline 決策**：固定 bar 由 `GlassAppBar` 量測 leading／actions 與標題避讓；相關動作採 `GlassButtonGroup(showDividers: false)`，群組內按鈕用透明樣式，不再自算 slot、文字寬度或左右補償。
- **Tripline 決策（2026-12-22 #1885，#716 修訂）**：浮動 header 的返回自成一顆玻璃圓鈕；頁面標題是 bar 上的純文字、不包玻璃膠囊（與捲上來的內容之間由頂部帶狀遮蔽隔開），分帳與地圖的行程下拉則是靠左的玻璃膠囊（§4.2）。相關動作收成一顆膠囊、帳號獨立一顆排最右；各動作採自然寬度，bar button 的手勢、鍵盤與動畫交給公開 `GlassButton`（分組演變見 [ADR-0004](docs/adr/0004-neutral-selection-surface-with-tinted-foreground.md) 第 4 節）。
- **Tripline 決策**：上下帶狀遮蔽採 `ProgressiveBlur` 與 `GlassScrollEdgeEffect` 的公開預設，取代六層 filter 與手調淡出遮罩。遮蔽位於內容與控制項之間並穿透觸控；地圖上的遮蔽帶用頁面色半透明，提高對比／降低透明度各自使用不透明區及套件羽化，不以 blur 歸零冒充降級。
- **HIG 必須**：destructive action 使用 system destructive role，放在 menu 尾端或確認流程。
- **Tripline 決策**：選單採 `GlassMenu` 公開面板、螢幕邊界調整與動畫；App 只轉接共同入口、立即且去重的業務回呼、Esc／系統 Back／焦點、展開狀態、停用原因與選取語意。觸發鈕是唯一具名節點，開啟時宣告 expanded、關閉即復原；系統 Back 先關選單不離頁。root host 以公開錨點連結隔離套件 route listener 的 build 階段錯誤；離頁或影響呈現的顯示設定改變時移除，鍵盤收起不移除。長標籤可換行，項目高度隨文字與粗體設定成長，不以固定大面板高度規避可及性問題（#308）。
- **Tripline 決策**：一般動作選單可在清單上方放一排快捷動作（字符在上、短文字在下，最多三格並排，對應 HIG medium 選單）；下方清單以分隔線分組，破壞性項目獨立成組置於尾端。每格短文字要單行放得下才並排；任一格放不下（放大文字或極窄寬度）整排改為同順序直列，文字與動作一個不少。快捷格的焦點／按壓底色取 `onSurface` 透明度，不寫死白色；短文字的完整名稱由可及性 label 補齊（「共編」讀作「共編設定」）。行程卡與行程詳情的三格是分享／共編／健檢；沒有權限的那格不出現，不補別的動作（#315、#761）。
- **Tripline 決策**：內容卡上的「⋯」入口不套玻璃、一般態無可見外框（`TpMoreMenuButton(plain: true)`），保留 44×44pt、tooltip 與可及性名稱；提高對比才補實心邊界。點擊「⋯」與長按都開錨定選單（項目範圍見 §4.3），不再使用底部純文字動作表；破壞性動作選取後仍進入既有確認流程。#319 真機已確認一般態無白框；選單面板材質見 §16.2 的 #319 決策。
- **Tripline 決策**：全 App 一般動作選單只有一套呈現（#316）。入口分三類：內容卡／內容列上的「⋯」一律 plain（行程卡、收藏卡、停留點卡、分享連結列）；共編成員列不放「⋯」，擁有者直接點列尾的角色改角色或移除；浮動 header 與固定 bar 上的 bar button 走玻璃（行程清單、收藏排序與選取、時間軸、列印）；內容裡的文字入口（探索地區、新增停留點地區、探索「更多」分類 chip）沿內容自然寬度，選單仍從觸發點附近展開。長按是「⋯」的常用子集（2026-12-24，§4.3）；沒有動作的對象不留可聚焦的空按鈕。
- **Tripline 決策**：行程清單分段篩選為「全部／我的／共編／已歸檔」（GLOSSARY「行程歸檔」）。前三者只算未歸檔，「已歸檔」列出所有角色的已歸檔行程；分段標籤不顯示數量。選單的「歸檔／取消歸檔」只給擁有者（行程卡「⋯」與行程詳情「⋯」），旅伴不出現；自成一組、置於刪除之前。歸檔不是破壞性動作：確認用一般 alert、確認鈕不用 destructive 紅；從詳情歸檔後詳情保持開啟、不導航。歸檔線上限定、不進離線佇列，離線與其他錯誤顯示「更新歸檔狀態失敗，請再試一次。」（403 為「只有行程擁有者能變更歸檔狀態。」）。
- **Tripline 決策**：值選項（地區、分類、排序、成員角色這類互斥的「目前值」）只以勾選標示目前值，不為每個值配圖示；一般動作以組為單位配 SF Symbol（整組有或整組沒有，§4.3），且同一動作全 App 同一字符：分享 `share`、共編 `person_2`、健檢 `waveform_path_ecg`、AI 相關 `sparkles`、下載 PDF `square_arrow_down`、匯出 JSON `chevron_left_slash_chevron_right`、異動紀錄 `clock`、刪除 `delete`、移除 `person_badge_minus`。刪除／移除獨立成組置於尾端。標籤不重複字符已表達的意思（「自訂地區…」不再前綴「+」）。不強迫每個選單湊三個快捷動作。

參考：[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)、[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)、[Menus](https://developer.apple.com/design/human-interface-guidelines/menus)。

### 4.2 目前行程選擇器

行程時間軸、地圖與分帳的標題列放「目前行程」選擇器：

```text
[目前行程名稱⌄]
```

- **Tripline 決策（2026-12-22 #716）**：地圖與分帳的選擇器是同一顆靠左的玻璃膠囊（`TpRootTitleMode.capsule`），捲動時一直在；長名稱截斷，不壓到右側按鈕。行程時間軸維持 hero 捲走後才出現的純文字標題。
- **Tripline 決策**：行程一覽、收藏、Bot、編輯、POI 詳情、表單與 Account sheet 不顯示行程選擇器。
- **Tripline 決策（2026-12-22 owner 決定）**：行程時間軸的 hero 在行程名稱旁放 `chevron.down` 切換鈕（44pt），開啟同一個「切換行程」sheet、讀法與標題列選擇器相同，不必等 hero 捲走才能切換；只有一個行程時不放。hero 在畫面上時標題列不顯示選擇器，捲走後才出現。
- **HIG 必須**：顯示目前行程名稱與 `chevron.down`；整體 tap target 至少 44pt。
- **Tripline 決策**：點擊後開啟 system selection sheet「切換行程」。目前行程以 checkmark 標示，選取後立即關閉。標題列左側是 ✕，行程放在圓角卡片；目前行程在最前，其餘依最近編輯排序（#764）。
- **HIG 建議**：行程清單較長時，selection sheet 提供搜尋；這是選擇器內搜尋，不是地圖或 Day 搜尋。
- **HIG 必須**：Header 可截斷過長名稱；selection sheet 顯示完整名稱。
- **HIG 必須**：VoiceOver 讀出「目前行程，{名稱}，按兩下切換行程」與 button／menu 語意。
- **Tripline 決策**：只有一個行程時隱藏 chevron 並停用切換；標題仍是目前行程資訊，文字維持所在 bar 的完整前景，不隨停用降淡。沒有行程時顯示「尚無行程」與建立入口。
- **Tripline 決策**：切換後維持目前 section。原 Day 在新行程存在時保留，否則選 Day 1；舊 POI 選取與 sheet 必須關閉。
- **Tripline 決策**：聊天草稿屬於行程；切換行程後保存舊草稿，切回時恢復，避免把內容送到錯誤行程。

### 4.3 對齊 Apple 內建 App（iOS 27）

**Tripline 決策（2026-12-24）**：依 [raychiutw/trip-planner#1908](https://github.com/raychiutw/trip-planner/issues/1908) 實作，與 Web 同一套規則；與其他段落衝突時以本段為準，尚未改到的畫面不因此算錯。取捨見 [ADR-0023](docs/adr/0023-shared-look-with-web.md)、[Web ADR-0022](https://github.com/raychiutw/trip-planner/blob/master/docs/adr/0022-app-and-web-share-one-look.md) 與 [Web ADR-0021](https://github.com/raychiutw/trip-planner/blob/master/docs/adr/0021-form-chrome-follows-apple-built-in-apps.md)，參考畫面與尺寸見[研究](https://github.com/raychiutw/trip-planner/blob/master/docs/research/2026-12-24-apple-app-conventions-iphone-ipad.md)。

**色彩（App 與 Web 相同）**

| 角色 | 淺色 | 深色 |
|---|---|---|
| 頁面 | `#F4EDE3` | `#1E1712` |
| 卡片、側欄 | `#FDF9F2` | `#2D231B` |
| 主要文字 | `#2A1F18` | `#F3E9DC` |
| 次要文字 | `#655241` | `#C3B19E` |
| 分隔線 | `#DCCFBD` | `#4A3C30` |
| 主要按鈕底／字 | `#8A6038`／`#FDF9F2` | `#D0A576`／`#21170F` |
| 選中底／字 | `#EBDDCB`／`#6A4826` | `#4A3A2A`／`#E8CAA6` |
| hero 底 | `#E9D8C1` | `#3F2F20` |
| 刪除與錯誤的字 | `#B3261E` | `#FF8A7A` |

次要色和主色同一個色相，只分深淺：

| 色階 | 用在 | 圖示底 淺／深 | 淡底 淺／深 | 文字 淺／深 |
|---|---|---|---|---|
| 柔褐 | 景點、購物、活動與其餘 | `#8A6038`／`#D0A576` | `#EBDDCB`／`#4A3A2A` | `#6A4826`／`#E8CAA6` |
| 焦糖 | 住宿、交通、Bot | `#C99A63`／`#E9C897` | `#F7E8D3`／`#4D3D27` | `#7D5226`／`#F2DBB4` |
| 深可可 | 餐飲、收藏 | `#5A3A22`／`#B07D4B` | `#E8D8C7`／`#3D2A1A` | `#4F3119`／`#E3BD92` |

- 不用純白、純黑與漸層。列印與 PDF 例外，底維持白色。
- 紅色只用於錯誤、刪除與緊急聯絡。分類一律另有圖示或文字，不只靠顏色。
- 卡片不加左邊框。hero 是實色，保留右上角同心圓。
- 地圖圖磚固定淺色；標記與路線維持日別色，地圖上的控制項跟著深淺色。
- 文字對比至少 4.5:1。

**按鈕（與 Web 相同，單位 pt）**

| 種類 | 尺寸 | 用在 |
|---|---|---|
| 圓鈕 | 44 × 44 | 標題列、地圖控制項 |
| 獨立膠囊 | 高 44、字 17 | 移動、複製、空白頁的主要動作 |
| 內容裡的膠囊 | 高 36、字 15，點擊區 44 | 列內動作、篩選標籤、加減、分段切換 |
| 日期與時間 | 高 36、字 17、灰底 | 在欄位下方展開 |
| 選單欄位 | 字 17、不加底、上下箭頭 | 分類、付款人、角色 |
| 整寬 | 高 50、字 17；iPad 與桌機最寬 360 並置中 | 頁面下方的動作 |

- 主要按鈕一律柔褐實底，不跟著次要色變；每側最多一顆。
- 刪除、撤銷、登出、停用只用紅字，不做成主要按鈕。
- 同一組按鈕大小相同，只用樣式分主次。停用時原位變灰。

**版面**

- iPad 與桌機相同：左側欄（主導覽、探索與行程清單）、中間主區、右欄。
- 720 到 1023 寬時收起側欄，留主區與右欄；沒開右欄時主區滿版，側欄由左上按鈕叫出，子頁也有這顆按鈕。720 以下是手機版面。
- 右欄第一層只有關閉，更深一層只有返回。編輯、移動、複製停留點、分享連結、支出明細與結算的直接連結也開在右欄。
- 只看可用寬度。右欄有未儲存內容時，關閉、換停留點、換行程都先確認；換主分頁與縮放保留內容。

**標題列按鈕**

| 情況 | 左 | 右 | Apple 的例子 |
|---|---|---|---|
| 一般子頁 | ‹ | 無，或「…」 | 設定、檔案 |
| 填表後才送出 | ✕（讀作「取消」） | ✓（讀作「儲存」「加入」或「建立」） | 行事曆新增、聯絡人編輯 |
| 沒有清楚符號的動作 | ✕ | 文字膠囊：「移動」「複製」 | 聯絡人的「編輯」 |
| 自動儲存，從右側推進的頁 | ‹ | 無 | 設定 |
| 自動儲存，由下而上的頁或視窗 | 無 | ✓（讀作「完成」） | 股市的觀察名單 |
| 只供檢視的視窗 | 無，或分享 | ✕（讀作「關閉」） | 地圖的地點卡 |

- 每顆看得到的外形都是 44×44pt。‹、✕、「…」是中性玻璃；✓ 與主要文字膠囊是柔褐實底。
- ‹、✕、✓ 不三顆並存，左右各最多一顆主要按鈕。
- ✓ 在必填未完成時維持原位並變灰；送出中換成進度圈，✕ 同時停用。
- 按 ✕ 時有未存內容，從按鈕位置展開確認，只列紅字「捨棄變更」。點旁邊回到編輯。沒有改動就直接關閉。
- 標題：視窗與手機子頁置中；iPad 整頁靠左。主分頁沒有可見標題（§4.1）。
- 標題列透明、沒有分隔線。捲動時頂部遮蔽要讓標題清楚可讀，寧可偏不透明。

**搜尋**

- 放在標題列下方：灰底膠囊，高 44pt，左側放大鏡，有文字才出現清除鈕。放在標題列裡才用玻璃。
- 聚焦後右側出現 44pt 的 ✕ 圓鈕，用來離開搜尋；此時篩選鈕讓位。清除只清文字，離開才結束搜尋。
- 用鍵盤送出，不放搜尋按鈕。能即時篩選的清單就邊打邊篩。
- 篩選套用時，清單上方寫出條件並可清除。
- iPad：行程過濾放側欄頂部；探索放內容頂部。

**選單**

- 上排最多三項快捷，下面依用途分組，刪除單獨在最後並用紅字。
- 圖示以組為單位：整組有，或整組沒有。排序、上移下移這類沒有清楚符號的組不放圖示。
- 「…」放完整項目。長按只放最常用的，以三組為目標，每一項都能在「…」找到。
- 沒有權限的項目不出現；暫時不能用的項目變淡。

**點選後怎麼開**

看內容從右推入，左上是 ‹。建立與編輯由下往上開視窗，左 ✕ 右 ✓，可往下滑關閉；下一步在同一個視窗裡推入，不疊第二個。

| 工作 | 手機 | iPad |
|---|---|---|
| 編輯停留點、移動、複製 | 接近全高的底部視窗 | 右欄 |
| 分享連結、異動紀錄、支出明細、結算 | 從右推入 | 右欄 |
| 新增行程、編輯行程、新增停留點 | 底部視窗 | 置中視窗 |
| 交通方式、筆記項目、記支出、記還款 | 底部視窗 | 置中視窗 |
| 管理地點、換景點、編輯地點資訊 | 在編輯停留點的視窗內推入 | 在右欄內推入 |
| 行程筆記、健檢、共編、探索 | 從右推入 | 在主區推入 |
| 地點卡 | 可拉高的面板 | 側邊浮動面板 |

- 編輯停留點的儲存方式由 [#1909](https://github.com/raychiutw/trip-planner/issues/1909) 決定。在那之前，App 按 ✓ 才儲存，用 ✕ 與 ✓；Web 自動儲存，只放 ✓。
- 探索：從收藏推入才有 ‹；iPad 從側欄直接開是主頁，不放返回鈕，標題與內容左緣對齊。加入行程開視窗，完成或取消都回到探索（#764）。
- 收藏：寬螢幕在清單上方用標籤篩選類型與地區，手機用底部視窗。小標寫目前的排序與數量；篩選中時清單上方列出條件，可逐一或全部清除。多選時標題列是「全選」與 ✓，手機底部分頁列換成移除列（#764）。
- 可以調整高度的視窗才放拖曳把手；固定高度的不放，仍可下拉關閉。
- 日期與時間：點欄位後，在那一列下方展開月曆或滾輪，不再疊一層視窗。
- 交通方式：最上面是起訖名稱、距離與時間，沒有資料時寫明狀態；下面每種方式一列，圖示、文字與打勾（flutter#759）。
- 行程筆記：先看五類方塊（圖示、數量、類名、第一筆名稱），點進去才是該類清單。點一列開編輯，刪除與「交還 Bot 維護」在表單最下方；行前須知不顯示分類，已存的分類保留；檢視成員直接看到所有有填的欄位（flutter#763）。

**表單版面**

- 欄位依主題分組，每組一張圓角卡片。名稱在左，目前值在右。
- 刪除放在最下方，自成一組，紅字，按了要確認。

## 5. Account 與 Settings

- **Tripline 決策**：Account 不是 root tab。每個內容頁的 `person.crop.circle` 開啟帶 Navigation Stack 的 Account sheet。
- **HIG 建議**：iPhone 使用可展開至全高的 system sheet；iPad 使用 form sheet 或 popover，空間不足時自適應為全高。
- **Tripline 決策**：compact Account sheet 由下往上進場、向下退場，不做從帳號 icon 放大的 morph；展開後接近全高，頂緣停在狀態列 safe area 之下、與浮動 header 同一道 8pt 溝槽，內容底色是實色語意 `surface`，與頁面同一組色票；卡片用 `surfaceContainerLow` 高一階，深色也一樣（#767，不再另設 elevated 色階）。占比由實際 safe area 推導，不寫死單一機型的像素或比例（#317 對照 Apple Music 帳號影片）。
- **HIG 必須**：Account 使用 grouped list、inset separator、system controls 與標準 navigation。
- **HIG 必須**：一般、低頻設定集中在 Account；只影響目前任務的選項留在相關畫面。
- **HIG 建議**：避免在 App 內重複實作系統已有的全域設定。出處是 [Settings](https://developer.apple.com/design/human-interface-guidelines/settings)（頁面日期 2024-06-10）："Respect people's systemwide settings and avoid including redundant versions of them in your custom settings area."，強度為 avoid，不是 must；原文列舉的全域選項是 accessibility accommodations、scrolling behavior、authentication methods。Dynamic Type 與鍵盤不在原文列舉內，屬 Tripline 沿用的延伸範圍（§16.3 另有 Dynamic Type 要求）。
- **Tripline 決策**：App appearance 預設跟隨系統；使用者可在 Account 選擇「跟隨系統／淺色／深色」。選擇立即套用全 App、只保存在本機，登出不清除。
- **HIG 建議**：需要帳號時優先提供 Sign in with Apple，並清楚說明用途與權益。
- **HIG 必須**：關閉 Account sheet 後回到原頁，保留 Day、捲動位置、表單與未送出的聊天草稿。

### 5.1 App 鎖

- **Tripline 決策**：提供本機 App 鎖（Face ID／Touch ID，可退回裝置密碼），**預設關閉**，使用者在 Account →「安全性」開啟。純 client：不改後端、不改 session，驗證失敗或取消不登出、不清 session 與離線資料。
- **Tripline 決策（對 §5「避免重複系統認證偏好」與 Managing accounts 一句的明確取捨）**：App 鎖不是重做系統的解鎖偏好，而是 App 層級的資料保護 —— 手機已解鎖時，別人仍看不到行程與旅伴資料。因為字面上有歧義，所以預設關閉、由使用者主動開啟，並用裝置實際的驗證方式命名（「Face ID 解鎖」「Touch ID 解鎖」「生物辨識 解鎖」「裝置密碼 解鎖」），不使用籠統字眼。
  - 歧義的來源：[Managing accounts](https://developer.apple.com/design/human-interface-guidelines/managing-accounts)（頁面未標日期）："In general, avoid offering an app-specific setting for opting in to biometric authentication. People turn on biometric authentication at the system level, so presenting an in-app setting is redundant and could be confusing."。強度是 avoid 且帶 "In general"，不是 must；脈絡是帳號登入的認證方式（opting in），App 鎖處理的是「冷啟動是否再驗證一次」，HIG 沒有明確區分兩者，因此判定為字面有歧義、傾向容許，不是違規。
  - 支持的一手句：[Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)（2023-06-21）："To further protect access to apps that people keep logged in on their device, use biometric identification like Face ID, Optic ID, or Touch ID."。Tripline 的 session 長期存在 secure storage，屬於這個情境；該句沒有要求預設開啟，也沒有禁止提供開關。
  - 取捨：預設關閉、使用者主動開啟是 Tripline 的做法，HIG 原文並無「預設關閉」的要求。
- **Tripline 決策**：鎖定時機是冷啟動，以及離開前景超過 1 分鐘再回來；短暫切 App 不鎖。1 分鐘為固定值，不開放設定。冷啟動若已為讀受保護的登入憑證驗證過生物辨識（生物辨識登入），就不再鎖一次；離開前景超過 1 分鐘回來照舊上鎖（ADR-0019）。
- **Tripline 決策**：鎖定畫面蓋住所有路由與 sheet，一出現就自動喚起系統驗證；取消或失敗後留在鎖定畫面，提供「使用 … 解鎖」重試與「登出」。登出前確認，並明講未同步變更會遺失。
- **Tripline 決策**：開啟與關閉都要先通過一次驗證，避免別人代為關閉。
- **Tripline 決策**：登入後不主動詢問是否開啟，只能在設定頁開啟（ADR-0019，取代先前「新登入後詢問一次」的決定）。
- **Tripline 決策**：登出清除「是否開啟」（App 鎖屬於這台裝置上這個登入）。
- **Tripline 決策**：裝置不再有生物辨識與密碼時自動關閉並簡短告知，不得把使用者鎖在 App 外。
- **Tripline 決策**：Face ID 權限在使用者於設定頁開啟時才由系統請求（§15 just-in-time）；鎖定畫面與開關須有清楚的 semantics，並隨 Dynamic Type 與 Reduce Motion。
- **Tripline 決策**：App 鎖開啟時，離開前景（inactive）就以純色加鎖頭蓋住內容，App 切換器截圖不會露出行程與旅伴資料；未開啟不遮蔽。此條取代先前「不遮蔽」的決定，對應 #462 故事 14。材質與 Face ID 實際流程須真機驗收。

### 5.2 生物辨識登入

- **Tripline 決策**：登入只走系統瀏覽器（OAuth PKCE），App 內沒有密碼表單，也不保管密碼（ADR-0014）。App 內沒有獨立登入頁，歡迎頁（`/welcome`）是唯一入口（含「建立帳號」通往 `/signup`）；舊 `/login` 連結轉到歡迎頁並保留 `redirect_after`、`verified=1`（歡迎頁顯示「信箱已驗證」提示）。登入或解鎖進行中以不透明進度畫面蓋住歡迎頁內容，成功直接換到行程頁，不先露出歡迎頁。
- **Tripline 決策**：生物辨識登入＝refresh token 改存成「讀取時要通過目前登記的生物辨識」的 Keychain／Keystore 項目；冷啟動讀取時由系統跳出 Face ID／Touch ID，之後的 refresh 輪替改寫進另一個槽位（新增項目＋刪舊項目，不對既有的受保護項目原地更新），預期不會再次跳出（iOS 行為未經真機證實）。Android 的 biometric 項目放在獨立的 `storageNamespace`（'biometric'），否則 plugin 以第一次呼叫的選項初始化同一個實例，biometric 設定會被忽略；舊版（0.40～0.41.2）留在原實例的項目於下次讀取時遷移（取消驗證回鎖定、其餘退化成重新登入）。預設（未開啟）用裝置密碼等級保護；裝置沒設密碼時不落地，每次開 App 重新登入。
- **Tripline 決策**：開啟有兩個入口，都只驗一次生物辨識（不能改用裝置密碼）：① web 登入頁的生物辨識鈕（導回時 server 帶旗標，App 直接驗證；取消則照一般方式保存，登入照常完成）；② 設定列「安全性」的開關，只在裝置有生物辨識時出現。關閉改回一般保存，不確認、不驗證、不登出。登入後不再詢問是否開啟，也沒有到 web 重新驗證密碼的流程（ADR-0019）。與 App 鎖互相獨立。
- **Tripline 決策**：受保護的憑證沒通過驗證時，停在歡迎頁，登入鈕改為解鎖（冷啟動讀憑證時系統已跳一次驗證，取消後停在歡迎頁，使用者按登入鈕才再解鎖），不當成已登出；生物特徵變動使項目失效時清掉憑證並回到未登入，要求重新登入。
- **Tripline 決策**：按鈕以裝置實際方式命名（「Face ID」「Touch ID」「生物辨識」），不使用籠統字眼。真機行為（Keychain access control、Android Keystore）須實機驗收（#490）。

參考：[Settings](https://developer.apple.com/design/human-interface-guidelines/settings)、[Managing accounts](https://developer.apple.com/design/human-interface-guidelines/managing-accounts)、[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)。

## 6. Search

- **Tripline 決策**：行程列表與收藏列表使用內容頂部的 inline search field，外形與離開方式見 §4.3。
- **Tripline 決策**：地圖、Day／行程時間軸、聊天與 Account 不提供頁面搜尋。
- **Tripline 決策**：新增行程 POI 的 scoped task 可保留自己的搜尋；它不等於地圖頁搜尋。
- **HIG 必須**：placeholder 明確描述範圍，例如「搜尋行程」或「搜尋收藏」。
- **HIG 建議**：本地資料隨輸入即時更新，提供 clear button，先顯示最相關結果。
- **HIG 必須**：取消或清除搜尋不得改變其他篩選、選取或捲動狀態。
- **HIG 必須**：鍵盤 Search action 可執行搜尋；點欄位外或拖曳列表只收鍵盤，不清除查詢。

參考：[Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)、[Searching](https://developer.apple.com/design/human-interface-guidelines/searching)。

## 7. Bottom accessory

- **HIG 必須**：bottom accessory 與 root tab bar 是兩個層級；展開時允許形成兩排。
- **Tripline 決策**：同一畫面同時最多一個 bottom accessory。（[Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)，2026-06-08，只描述單一 attached accessory 的情境，如 Music 的 MiniPlayer，沒有「最多一個」的條文；原標「HIG 必須」查無原文，已改標。）
- **HIG 建議**：有可捲動內容時，可依系統 tab-bar minimization 在向下捲動後把目前 tab 與 accessory 移到同一排；捲回頂端或點目前 tab 時恢復。
- **Tripline 決策**：不得因畫面存在一般表單欄位就縮小 tab bar。
- **HIG 必須**：鍵盤開啟後，輸入 accessory 移到鍵盤上方；root tab bar 隱藏。
- **HIG 必須**：accessory 遵守 home indicator、safe area、Dynamic Type 與 Reduce Motion。

### 7.1 聊天 composer

- **Tripline 決策**：composer 是聊天頁持續存在的 bottom accessory。
- **Tripline 決策**：composer 沒有左側 `＋`，也沒有附件或新增行程項目入口；輸入框從 leading 起延伸，由 1 行長到最多 4 行，之後內部捲動。新增停留點走時間軸各 Day 的既有入口（#314）。
- **Tripline 決策**：glass 內不巢狀填色元件。composer 只有單一玻璃表面，輸入區沒有內層填色與邊框，文字直接寫在玻璃上；placeholder 用次要文字色，游標用 tint；外圓角與 root tab bar、POI accessory 共用同一個圓角值。設計稿見 `docs/design/chat-composer-glass.html`。
- **Tripline 決策**：空白時右側顯示純圖示麥克風（無底）；有文字時切換為實心 tint 圓形送出鈕（視覺 32pt、點擊區 ≥44pt、反白向上箭頭）。依據：HIG Color「強調主要動作時把顏色套在背景而非符號」，屬 HIG 建議；送出中保留進度指示與「送出中」語意。
- **Tripline 決策**：Return 換行；外接鍵盤使用 Command–Return 送出。
- **HIG 必須**：切換 tab、開啟 Account 或暫時離開 App 時保留草稿。
- **HIG 必須**：首次啟動語音時才請求麥克風權限。

## 8. Day selector

- **Tripline 決策**：行程時間軸顯示 `Day 1…Day N`；地圖顯示 `全部、Day 1…Day N`。
- **Tripline 決策**：Day selector 固定在 inline Header 下方的內容頂部，不進入 root tab bar 或 bottom accessory。
- **Tripline 決策**：它是可水平捲動的 Day selector，採 system segmented appearance；不得宣稱為原生可捲動 segmented control。
- **Tripline 決策**：以 Liquid Glass 1.29.0 公開 `GlassSegmentedControl.scrollable` 提供選取底、自然欄寬與置中；`id` 採選項值、`selectionAlignment` 採 `center`、`dragBehavior` 採 `scroll`，不外包第二層玻璃。
- **Tripline 決策**：保留 App 水平內容、穩定操作 key、44pt 觸控高度與鍵盤方向鍵薄整合。套件尚未將 Reduce Motion 接入置中捲動，透過公開 `scrollController` 將動畫改為直接定位；不自行計算欄寬、捲動中心或延遲。
- **HIG 建議**：所有選項維持同一視覺分組，選中項清楚，避免同時混入地圖／行程切換等 action。
- **HIG 必須**：選中 Day 自動保持可見並盡量置中；邊緣露出部分下一項，提示可捲動。
- **HIG 必須**：每個選項至少 44pt 高，寬度隨 Dynamic Type 增加，不縮字。
- **HIG 必須**：水平滑動只瀏覽選項，點擊才切換 Day；內容區不支援左右滑動切 Day，避免和 edge-back 衝突。
- **Tripline 決策**：再次點選目前 Day 保留原範圍動作（時間軸回到當日開頭）；鍵盤 Enter／Space 重新啟用目前範圍。讀屏普通點按採套件預設，另提供「重新選取目前範圍」具名動作；不增加重複語意節點。
- **HIG 必須**：VoiceOver 讀出「第 {n} 天，共 {total} 天，已選取」；外接鍵盤可用左右方向鍵移動。
- **HIG 必須**：Reduce Motion 開啟時取消自動捲動動畫。

Apple 建議 iPhone segmented control 約不超過五項；Tripline 為了長行程保留連續 Day 瀏覽，因此把此組合明確列為產品決策。參考：[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls)。

## 9. 地圖與 POI

### 9.1 地圖

- **Tripline 決策**：地圖頁不提供搜尋。
- **HIG 必須**：保留地圖原生 pan、pinch zoom、rotate、double-tap 與 POI 手勢；上層控制不得攔截地圖空白區。
- **Tripline 決策**：定位使用獨立 floating control。（Maps 與 Privacy 頁查無此句；原標「HIG 必須」，已改標。）
- **HIG 建議**：首次點擊定位控制才請求位置權限。[Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)（2023-06-21）："Ideally, wait to request permission until people actually use an app feature that requires access."，強度是 ideally／should；另 Core Location 的 location button 首次點擊才顯示標準 alert。
- **Tripline 決策（#762）**：定位鈕上方是地圖樣式鈕，選單依序為「路線圖／衛星／混合」並勾選目前樣式，讀屏讀出目前樣式；切換只換底圖，標記、路線、所在位置、選取與鏡頭都不變。兩顆鈕合成同一顆直式玻璃膠囊（`TpToolbarActionGroup(direction: Axis.vertical)`，每格 44×44、各格相連，#765）；大字級或矮螢幕放不下時同一顆改橫排，不壓到底部卡片與版權標示。
- **HIG 必須**：地圖控制元件、標記與文字在 App 的 Light／Dark appearance 下維持對比。
- **Tripline 決策**：App appearance 只切換地圖上的控制元件與 overlay；地圖 provider 圖磚維持既有日間樣式。
- **Tripline 決策**：地圖玻璃沿用套件公開 `platformViewBackdrop` 共存路徑；這不表示 shader 能折射原生圖磚。全範圍去留與裝置驗收缺口見[1.4.1 遷移紀錄](docs/liquid-glass-1.4.1-migration.md)。
- **Tripline 決策**：切換 `全部／Day` 同步更新標記、路線與行程 POI accessory。
- **Tripline 決策（2026-12-22 #723）**：直接疊在地圖上的短提示（「此範圍尚無地點座標」、路線錯誤與重試）沿用景點膠囊的玻璃底與主文字色（§9.2），不直接把文字畫在圖磚上。標記白底上的編號用日別色的同色系深階（與 Web `DAY_TEXT_ON_WHITE` 逐色一致），外圈與路線維持原日別色；聚焦標記的編號取黑或白中對比較高者。文字對比一律 ≥4.5:1。
- **Tripline 決策（2026-12-22 #727）**：路線載入中以 44pt 玻璃圓底加主文字色進度圈表達，放在 Day 列下方靠左，與路線錯誤提示同一個位置，不與其他控制項重疊；進度圈對實際合成後的底色 ≥3:1，讀屏讀出「路線載入中」。
- **HIG 必須**：marker、route 不只靠顏色區分；需搭配編號、線型、選取狀態與 semantics。

### 9.2 行程 POI accessory

```text
[目前範圍的行程 POI 橫向卡片列]
[行程　地圖　收藏　Bot]
```

- **Tripline 決策**：目前範圍有行程 POI 時，卡片列持續顯示在 tab bar 上方；沒有 POI 時隱藏 accessory，改在地圖內顯示簡短空狀態。
- **Tripline 決策**：點行程 marker 時，卡片列捲到對應 POI；滑動卡片時，地圖聚焦對應 marker。
- **Tripline 決策**：卡片列水平滑動，不循環、不製造假資料，並露出下一張卡作為滑動提示。
- **Tripline 決策**：行程 POI accessory 沒有垂直拖曳、detent 或 grabber。
- **Tripline 決策**：行程 POI accessory 只有外層**單一玻璃表面**（圓角與 root tab bar 同心）；卡片本身完全透明，不填色（目前卡也不填底色）、不畫外框與陰影，避免玻璃內再巢狀一塊亮底（§16）。版型是精簡單行：玻璃高 68pt、編號徽章 32pt、標題下一行是「時間 · 類型」；卡片之間以 1pt、前景色 30% 的分隔線區隔（第一張前不畫；0.5pt 在玻璃上看不見），間距緊湊。accessory 浮在底部帶狀遮蔽之上（距 tab bar 16pt），否則帶狀遮蔽會在玻璃下緣壓出一條黑帶。目前卡只用前景表達：徽章變實心（數字取黑或白中對比較高者）、標題加粗；其餘卡徽章維持 16% 填色加 1.5pt 環，數字用前景色。Google POI 卡有兩列，仍用 88pt。設計稿見 [poi-accessory-single-glass](docs/design/poi-accessory-single-glass.html)（[預覽圖](docs/design/poi-accessory-single-glass.png)，方案 C＋分隔線）。
- **Tripline 決策（#767）**：路線圖圖磚固定淺色，衛星與混合維持實景；圖磚上的導覽控制項（日期選擇器、root tab、POI 卡片文字）跟著 App 深淺，與其他頁面同一組底色與前景；無障礙降級（提高對比、降低透明度）改用不透明的卡片色。
- **Tripline 決策（#767，取代 #716 的深底白字）**：景點膠囊與 Day 列同一份玻璃，主標、序號與「尚無位置」用 `onSurface`、副標用 `onSurfaceVariant`；Google 地點膠囊的名稱與動作同為 `onSurface`。文字對**實際合成後**的底色在白、黑圖磚與淺、深色模式都要 ≥4.5:1，由 `test/ui/tp_map_controls_legibility_test.dart` 以真畫面的像素守門。
- **Tripline 決策**：目前選取的卡不另畫選取底，以粗體標題與實心徽章表達；未選取的卡不畫底色、外框或分隔線，只靠間距區隔（同時最多看到目前卡與露出的下一張，分隔線不會有出現的位置）。
- **Tripline 決策**：不顯示頁碼點，也不顯示 `N / M` 計數；位置資訊由「露出下一張卡」、編號徽章與 semantics（第 N 個，共 M 個）承擔。編號徽章為當日 pin 色 16% 填色加 1.5pt 圓環（地圖逐日色是既有 rainbow 例外）。
- **Tripline 決策**：選取外部 POI 時，以外部 POI compact card 暫時取代行程 POI 列；關閉後恢復原本 Day、卡片位置與 marker 狀態。
- **HIG 必須**：卡片需顯示名稱、時間與本地化類型；缺位置時明確顯示「尚無位置」。
- **HIG 必須**：卡片高度隨 Dynamic Type 增加，不裁切必要內容。
- **HIG 必須**：外部 POI 不經明確加入流程就不得寫入目前行程。

## 10. 日期與時間輸入

### 10.1 日期

- **HIG 必須**：點擊日期欄位後開啟 system calendar date picker，不自行製作月曆。
- **HIG 必須**：年月日順序、每週首日、月份與星期文字跟隨裝置 locale。
- **HIG 必須**：欄位顯示本地化完整日期；資料層仍使用既定 date-only 格式。
- **HIG 必須**：停用不合法日期，例如結束日早於開始日或超出業務允許範圍。
- **Tripline 決策（2026-12-24）**：月曆與時間滾輪在欄位下方展開（§4.3），選了就更新這張表單；表單按 ✕ 時一併放棄。
- **HIG 必須**：VoiceOver 讀出完整日期與選取狀態。

### 10.2 單獨時間

- **HIG 必須**：只選擇時與分時使用 system time picker，不混入日期或秒。
- **Tripline 決策**：分鐘間隔固定為 5 分鐘。
- **Tripline 決策（2026-12-24 #764）**：時間欄位、滾輪與顯示一律 24 小時制，與時間軸和 Web 相同，不跟隨系統的 12／24 小時偏好。
- **HIG 必須**：起訖時間分開選擇，錯誤顯示在相關欄位附近；不得靜默改寫使用者選擇。
- **HIG 必須**：VoiceOver 讀出與畫面相同的時間，例如「15:25」。

參考：[Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers)。

## 11. 表單與 sheet

- **Tripline 決策**：compact Account、編輯與選擇 sheet 採 Liquid Glass 1.29.0 公開 `GlassModalSheetScaffold` 的材質、圓角、margin 與捲動交接；fixed 僅提供 `{large}`，resizable 提供 `{medium, large}`。面板底色由 `tpSheetGlassSettings` 統一為不透明的頁面色（§5）；畫面程式仍只取 `colorScheme`。不再固定 93%／62% 高度或手動 28／0 圓角。large 停留高度不用套件寫死的 90pt 頂部 inset，改以公開 `fullSize` 由狀態列 safe area 加 8pt 溝槽推導（`appSheetLargeHeight`），旋轉後依新尺寸重取；medium 仍是套件預設。
- **Tripline 決策**：regular Account 保留置中、最多 560×720 的 form sheet 與同一個 Navigator，底色與手機相同，用主題頁面色，不是中性灰（#764）。這是 App 的版面契約，不套用手機的底部 detent，也不反推套件內部留白。
- **HIG 必須**：材質與拖曳交給套件，關閉權限留在 App。外點、拖曳與系統返回都不得繞過送出中鎖定或子頁的未儲存保護；拒絕後 sheet 復位。降低動態效果時取消 route 進出位移、放手後的吸附彈性、裝飾縮放與伸縮；旋轉後依新尺寸定位，保留草稿與關閉保護。提高對比與降低透明度各自保留不透明降級。
- **HIG 建議**：短而單一任務的新增／編輯使用 system sheet；較長、多步驟或需要完整上下文的流程使用 push navigation。
- **Tripline 決策（2026-12-24，取代 #1877 的文字部分）**：表單 sheet 左側 ✕（讀作「取消」）、右側 ✓（讀作實際動作）；自動儲存與只供檢視的 sheet 只留一顆，見 §4.3。
- **HIG 必須**：沒有變更時可直接關閉；有未儲存內容時，返回、取消或拖曳關閉都先詢問是否捨棄。
- **HIG 必須**：儲存期間阻止重複提交並顯示 progress；成功後才關閉。
- **HIG 必須**：儲存失敗時保留全部輸入，錯誤顯示在相關欄位或持續性頁面狀態。
- **HIG 必須**：鍵盤 Next／Done、焦點順序與 Full Keyboard Access 順序一致。
- **HIG 必須**：同時只呈現一個 sheet；第二個 scoped task 應在現有 Navigation Stack 中 push。

## 12. 刪除動線

所有刪除都是不可復原的 Tripline 產品決策。

### 12.1 入口

- **Tripline 決策**：swipe action、`…` menu、context menu 與詳情頁可提供刪除入口，但全部導向同一確認流程。
- **HIG 必須**：swipe 只揭露紅色「刪除」；停用 full swipe 直接執行。
- **HIG 必須**：menu 中的刪除放在尾端、與其他動作分隔並標示 destructive role。
- **HIG 必須**：所有刪除入口使用相同名稱、結果與 accessibility label。

### 12.2 確認

- **HIG 必須**：確認畫面顯示對象名稱、影響與「無法復原」。
- **HIG 必須**：安全選項為預設焦點；破壞性按鈕明確寫「刪除」，不用「確定」。
- **HIG 必須**：刪除按鈕使用 system red；不得只靠顏色表達危險。
- **HIG 必須**：刪除帳號等高影響操作需重新驗證身分。
- **Tripline 決策**：移除其他裝置的登入（單一裝置或其他所有裝置）前需驗證身分：App 用 Face ID／生物辨識或輸入密碼，Web 輸入密碼。驗證取消或失敗時不登出任何裝置。App 先確認影響，再用 Face ID／生物辨識（不接受裝置密碼）；裝置不支援、未設定或沒通過才改輸入帳號密碼，使用者取消就停止。密碼不正確留在輸入畫面，試太多次說明何時再試，帳號沒有密碼時提供「設定密碼」。密碼不保存、請求不自動重送；離線時不能按並說明原因（#769）。

### 12.3 執行結果

- **HIG 必須**：執行中鎖定重複提交並顯示 progress。
- **Tripline 決策**：伺服器成功後才從畫面移除資料；失敗時保留原資料與選取狀態並提供重試。
- **Tripline 決策**：不提供 Undo、垃圾桶、復原期限或 restore API 動線。
- **HIG 必須**：完成後焦點移到合理的下一個項目或頁面標題，VoiceOver 宣告結果。

本節覆蓋舊的收藏 Undo／restore 設計與後端交付文件。

## 13. 拖拉與滑動

- **HIG 必須**：保留 iOS leading-edge 返回手勢，不在內容區配置會衝突的整頁水平手勢。
- **HIG 必須**：可排序列表使用明確 drag handle；整張卡片不得同時兼任 tap、context menu 與拖曳入口。
- **Tripline 決策**：行程項目可在同 Day 排序或拖到另一 Day；drop 成功後一次同步來源與目的 Day，失敗則完整還原。
- **HIG 建議**：拿起、跨越有效 drop target 與放下時使用克制的 haptic，並支援邊緣自動捲動。
- **HIG 必須**：拖曳中的 preview、插入位置與不可放置狀態必須可見，不能只靠顏色。
- **HIG 必須**：VoiceOver、Switch Control 與 Full Keyboard Access 提供「上移／下移／移至其他天」替代 action。
- **HIG 必須**：列表 swipe 只揭露動作；不可復原刪除必須再確認。
- **Tripline 決策**：Day selector 與 POI carousel 使用水平滑動；bottom sheet 使用垂直拖拉切換 detent；兩者的 hit region 不重疊。
- **HIG 必須**：Reduce Motion 開啟時，拖曳後的重新排列不用彈性或長距離動畫。

## 14. 載入、回饋、離線與錯誤

- **HIG 建議**：首次載入使用 system progress indicator 或接近最終版型的靜態 skeleton，不顯示空白畫面。
- **HIG 必須**：更新既有資料時保留舊內容，只顯示低干擾更新狀態。
- **Tripline 決策**：行程與收藏列表支援 pull to refresh。
- **HIG 必須**：成功時優先直接更新畫面，不為每個成功動作顯示 modal 或提示。
- **HIG 必須**：欄位錯誤顯示在欄位附近；頁面錯誤使用持續可見、可重試的狀態；只有阻斷流程或需要立即決定時使用 Alert。
- **HIG 必須**：離線時保留可用快取並顯示持續性離線狀態。無法離線執行的動作仍可被理解，點擊後說明原因。
- **HIG 必須**：Root tabs 不因離線、空狀態或錯誤消失。
- **HIG 必須**：載入、錯誤與完成狀態需透過 live region 或等效 semantics 對 assistive technology 宣告。
- **Tripline 決策**：同步衝突視窗每筆一組單選、右上「完成」（沒選任何一筆時直接關閉，不預選）。採用對方的版本時，分帳只有自己改到的欄位仍會送出，「放棄這次修改」才全部不送。分帳的每組標示類型（雙方都改到／被拒絕、請修正／刪除與修改衝突）、金額依幣別最小單位格式化、金額與分攤一起選；被拒絕的支出與還款以「修正…」直接打開編輯，送出後移除那筆（trip-planner#1856）。

## 15. 系統權限

- **HIG 必須**：所有權限 just-in-time 請求，不在首次啟動集中索取。
- **Tripline 決策**：首次使用定位、麥克風、通知、行事曆或附件功能時才請求相應權限。
- **HIG 建議**：照片與檔案優先使用 system picker，能避免永久權限時不索取。
- **HIG 必須**：權限前文案說明具體用途與價值，不使用泛稱。
- **HIG 必須**：拒絕後不反覆跳系統 prompt；在功能位置說明影響，必要時提供前往系統設定。
- **HIG 必須**：權限不足不得導致資料遺失、無限 loading 或沒有出口的畫面。

## 16. 視覺系統

### 16.1 Color

- **HIG 必須**：背景、surface、文字、separator、disabled 與語意狀態使用 dynamic system colors，不維護暖白／暖褐完整自訂 palette。
- **Tripline 決策（2026-12-24，取代上一條的底色與文字部分，[ADR-0023](docs/adr/0023-shared-look-with-web.md)）**：改用與 Web 相同的暖色，隨 #1908 實作；色值見 §4.3「色彩」。
- **Tripline 決策**：保留一個可適應 Light、Dark 與 Increased Contrast 的暖褐 app tint，只用於選取、link 與主要動作。
- **Tripline 決策**：品牌棕分「前景」與「底色」兩個用途（取代 #550 的單一 tint）：淺色所有前景文字與圖示（`colorScheme.primary`）一律用深棕 `#6F4C2C`（tintDeep，對白 7.65:1、對選中底 6.2:1、對 `#E5E5EA` 6.09:1），選中與否靠底色與字重區分；`#8A6038`（tint）只留給底色、邊線、填色等非文字用途，程式取 `colorScheme.tintFill`（`lib/theme/tokens.dart`）。深色不變（`#D0A576` 同時是前景與底色）。守門在 `test/theme/foreground_tint_test.dart`。
- **已知例外（#550，已由上條解除）**：原 root tab bar 選中標籤 4.39:1、對話框品牌色動作 4.0～4.4:1 的例外，隨前景改用 tintDeep 不再存在。
- **Tripline 決策（#765）**：確認框、提示與動作表用 `TpAlertDialog`／`TpActionSheet`（`lib/ui/tp_dialog.dart`），不用 Cupertino 內建的灰底：底色 `surfaceContainerLow`、分隔線 `outlineVariant`、按下 `surfaceContainerHigh`、一般動作 `primary`。排列照 iOS：兩個短動作並排、放不下改直排，動作表的取消自成一塊，按住後可滑到另一個動作再放開。破壞性動作用 Tripline 破壞性紅（淺 `#B3261E`、深 `#FF8A7A`），以 `tpDestructiveActionStyle` 覆寫並保留 `isDestructiveAction` 語意；停用時淡化同一個紅（WCAG 不要求對比）（#551）。
- **Tripline 決策**：淺色次要文字（`secondaryLabel`）不採 iOS 系統值（#3C3C43 @60%，對白底 3.44:1、對 #F2F2F7 3.29:1），改為 @75%，在白、secondary、tertiary 三層底色上都達 WCAG AA 4.5:1；深色維持系統值。由 `app_theme_test` 守門。destructive 紅字（對白底 3.55:1）維持系統值，未調整。
- **HIG 必須**：destructive、warning、success 使用系統語意色，不套品牌 tint。
- **Tripline 決策**：地圖 Day marker／route 可使用資料編碼色，但必須搭配編號或線型。
- **Tripline 決策**：App Icon 保留現有座標圖釘識別。
- **HIG 必須**：不使用顏色作為唯一資訊來源。

參考：[Color](https://developer.apple.com/design/human-interface-guidelines/color)、[Branding](https://developer.apple.com/design/human-interface-guidelines/branding)。

### 16.2 Liquid Glass

- **HIG 必須**：Liquid Glass 是功能層，不是內容層。
- **Tripline 決策**：依 #303／#304 固定 liquid_glass_widgets（目前 1.29.0，採 `GlassThemeData.ios27()`），共用表面可以調整套件公開的材質與品質參數，但必須遵守 Apple HIG 規範；保留品牌 tint 前景與獨立無障礙降級，不重建舊 shader 校準外觀。
- **Tripline 決策**：#319 以 iPhone 14 Pro／iOS 16.6 真機對照 Apple Music 參考圖後，四項明文偏離套件預設（以下量測數據皆在 liquid_glass_widgets 1.4.1 classic 材質下取得；升級 1.29.0／ios27 後尚未重測，待 TestFlight 真機重新驗證）：
  1. 導覽玻璃 `fresnelStrength` 上限 0.5（`tpNavigationFresnelStrength`；套件預設較低時沿用預設，ios27 預設為 0）。修正前真機在深色四邊量到均一亮環 +73（bar button／標題膠囊）～ +112（root tab bar），Apple 參考只有頂緣 +50～+65、側邊 0。0.26.7 真機重量測：bar button／標題膠囊降到 +57～+65（約 −18%），root tab bar 幾乎沒變（+95～+110）；淺色白底維持 +0～+4。
  2. 選單面板使用 `tpMenuGlassSettings` 與 blur 24，避免後方標題字形干擾。底色與導覽玻璃同色系、不透明度 96%（`ColorScheme.menuGlass`，#767），不另加白膜。保留既有排列、分組、圓角與共用邊緣光；提高對比／降低透明度各自使用 `surfaceContainerLow` 不透明底。#319 舊配方的量測保留於 ADR-0004，不作為新底色的驗收證據。
  3. 導覽玻璃 `lightIntensity` 取套件 theme 預設的 0.35 倍（`tpNavigationLightIntensityScale`：深 0.7 → 0.245、淺 0.85 → 0.2975）。root tab bar 走 `GlassTabBar.bottom` 的 premium 路徑，其邊緣高光 ∝ `lightIntensity`，且套件把光源反方向的 lobe 寫死為 0.8，所以是全周環而不是只有頂緣；Fresnel 只佔 0.12 權重，減半才拿掉 0.06。以公開公式與 0.26.7 量測反推，0.35 倍預期讓 root tab bar 頂／左由 +110 降到約 +61、右／下由 +92 降到約 +50；側邊 0 是套件公開能力做不到的。淺色白底預期不變。
  4. 深色導覽玻璃 `edgeAbsorption` 0.3（`tpNavigationDarkEdgeAbsorption`；淺色維持套件預設 0）。浮動 header 的標題膠囊、「⋯」與帳號圓鈕的 `GlassContainer`／`GlassButton` 品質 fallback 是 `standard`，App 沒有提供 premium scope，因此不論 thermal 狀態都走 lightweight shader（同一畫面 standard 窗與 premium 窗都量到 +57～+65，tab bar 則是 +61 對 +110）；該 shader 的環由寫死的 `kRimAlphaBase 0.65`／`kMinRimVisibility 0.35` 主導，第 3 項對它只由 +59 → +57。`edgeAbsorption` 是該路徑末端唯一公開的 rim 壓低參數（`rim × (1 − 0.3 × dirScale)`，對側壓得比主光側多），預期 header 頂／左 +57 → 約 +42、右／下 → 約 +30，並讓 root tab bar 再降到約 +58／+44。0.3 是套件文件「明顯 rim 暗化」的值，也是 Tripline 對照 HIG 參考選的產品取值，不是 Apple 的固定數值；0.12（「輕微」）推估只降 −6～−11，不足以稱為收斂。只在深色套用：premium 的 absorption 先乘在折射體色再 mix 高光，淺色白底若套 0.3 推估相對白底 −40／−78，會刻出暗框。
  第 3、4 項原為公開公式與修正前量測推導的預期效果；0.26.8（`816ef76`，run 34591742975）同裝置重量測結果如下：header 圓鈕 +47／+33／+43／+32、標題膠囊 +45／+43／+30、root tab bar +71／+68／+52（高於推估的 +58／+44，最亮側已落到參考頂緣量級），全周白光減弱並轉為方向性、無黑框；側邊細環是套件公開能力極限，已接受，不再加光照修正；淺色白底 +1～+4 不變。細節見 [1.4.1 遷移紀錄](docs/liquid-glass-1.4.1-migration.md)。不強制 header 走 premium（同裝置已有 thermalDegradation 紀錄）、不改 shader、不動 `refractiveIndex`、不加各 feature 參數；媒體 frosted 路徑不讀 `edgeAbsorption`，無障礙降級仍歸零。
- **Tripline 決策**：導覽玻璃 blur 固定 10（`tpNavigationGlassBlur`），是相對 ios27 預設 0.6（classic 預設 4）的刻意偏離：使用者要求模糊更明顯，讓後方文字在膠囊內不可辨識；這是產品取值，不是 Apple 的固定數值，可依真機觀感調整，但不得低於 ios27 預設。root 上下遮蔽帶與 Day selector 遮蔽帶的 `ProgressiveBlur` 採 maxSigma 24、falloff 0.6（`TpRootBandMaterial`）；root 帶的淡出層往帶外再延伸 16pt（`TpRootBandMaterial.fadeExtension`，帶的位置與內容起點不變）。Day selector 遮蔽帶從畫面頂端到 selector 下緣維持實色，其下 16pt 淡出；日期軌道非媒體時用 `surfaceContainerLow` 80% 底色。依據 [Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views)：pinned table header 應有較不透明的分隔。
- **Tripline 決策**：tab bar、toolbar、menu、sheet、floating controls、composer 與 POI accessory 可使用 Glass；列表、表單、卡片與主要內容使用 system surface。
- **HIG 建議**：避免 glass 內再巢狀 glass。[Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)（頁面未標 alert-date）："avoid overcrowding or layering Liquid Glass elements on top of each other."，強度是 avoid；原標「HIG 必須」，Materials、Tab bars 等頁查無 must 句。
- **Tripline 決策**：內容卡不得重複 blur 或 refraction。最接近的原文是 [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)（2025-09-09）："Don't use Liquid Glass in the content layer."（該句另有「暫態互動元件」例外），但「重複 blur 或 refraction」不是原文用語。
- **HIG 必須**：Reduce Transparency 使用不透明 system fallback；Increase Contrast 提高邊界與文字對比。
- **HIG 建議**：Glass 一般不著色，只在選取或主要強調使用暖褐 tint。

參考：[Materials](https://developer.apple.com/design/human-interface-guidelines/materials)。

### 16.3 Typography

- **HIG 必須**：全 App 使用 San Francisco／平台系統字與 system text styles，不載入自訂字型。
- **HIG 必須**：支援全部 Dynamic Type 尺寸，包括 Accessibility Sizes 與 Bold Text。
- **HIG 必須**：一般內容可換行；只有 toolbar、tab label 與短識別文字可合理截斷。
- **HIG 必須**：POI 卡、表單、聊天訊息與設定 row 隨文字增高，不以固定高度裁切。
- **Tripline 決策**：時間、數量與日期需要對齊時可使用 tabular figures。（[Typography](https://developer.apple.com/design/human-interface-guidelines/typography) 全頁沒有 tabular figures 的敘述，且本條本身是「可」；原標「HIG 必須」，已改標。）
- **Tripline 決策（2026-12-22 #716）**：全 App 不使用 Large Title（見 §4.1）。
- **Tripline 決策（字階，#544 A14）**：字階對照 Apple 預設（Large）字階——`displaySmall` 28（Title1）、`headlineMedium` 22（Title2）、`headlineSmall` 20（Title3）、`titleLarge`／`titleMedium`／`bodyLarge`／`labelLarge` 17（Headline、Body、按鈕）、`bodyMedium` 15（Subheadline）、`bodySmall`／`titleSmall` 13（Footnote）、`labelMedium` 12（Caption1）、`labelSmall` 11（Caption2，螢幕文字下限）。原本整組小一級（正文 15／13／12），與檢查表 B1「正文預設 17pt」不符。
- **Tripline 決策（刻意維持較小字級的元件）**：分兩種理由。① **幾何依舊字級校準**：chip、`TpTag` 與分段控制（15pt 半粗體；17pt 時分段控制五個選項放不下一列會退成直排）、狀態橫幅（聊天與離線，13pt；橫幅區塊不限高也不可捲動，AX5 下本來就會比螢幕高，改回 15 只會更早發生，限高加捲動另案處理）、地圖底部 POI 卡與 Google POI 卡（accessory 高度固定，Google 卡扣掉 44 的開啟鈕只剩 44，兩行 17pt 剛好 44 沒有餘裕，維持 15pt）、選單快捷動作的短文字（三格並排，13pt）。② **層級選擇（跟 HIG 一致，不是遷就測試）**：設定列的副標與值用 Subheadline 15（標題 Body 17，要拉開層級）、每日色卡標題下的摘要（「N 個停留點 · N km · N 小時」）用 Footnote 13（標題 20）。沒明寫字級的 `Text` 會吃 `Material` 預設的 `bodyMedium`（現為 15），新增 chrome 時要明寫。
- **Tripline 決策（縮字例外）**：起訖時間（停留點卡的 `09:30 - 11:00`；每日色卡已改顯示「N 小時」，不含起訖時間；半形冒號與等寬數字；原 D1 定版的全形冒號因字距過寬於 0.33.0 改回半形）維持單行，AX 字級撐破卡片寬度時才以 `FittedBox.scaleDown` 等比縮小。這是全 App 唯一允許的縮字處；其餘一律換行、重排或增高，不得縮字。

### 16.4 Icons 與 touch target

- **HIG 必須**：優先使用 iOS 16 已支援的 SF Symbols；自訂 icon 只有在沒有合適 system symbol 時使用。
- **HIG 必須**：symbol-only control 提供 tooltip、VoiceOver label 與至少 44×44pt 點擊區域。
- **HIG 必須**：icon 的 selected、disabled、loading 與 destructive 狀態使用系統慣例。

### 16.5 App Icon

圖形是圓角定位圖釘外框，中央為實心指南針箭頭。三種外觀維持**完全相同的輪廓與比例**，只換配色。

| 外觀 | 背景 | 圖形 |
|---|---|---|
| Default | 木棕 `#8A6038` | 奶油白 `#FFFBF5` |
| Dark | 棕黑 `#1A140F` | 木棕 `#8A6038` |
| Tinted | 等亮度灰 `#818181` | 白色（供系統著色） |

- **Tripline 決策**：不預先裁圓角，由系統套用遮罩。
- **Tripline 決策**：主圖保留足夠安全邊距，確保 20pt 小尺寸仍可辨識。
- **Tripline 決策**：iOS 沿用 `Assets.xcassets/AppIcon.appiconset` 的 Single Size 格式，提供 Default／Dark／Tinted 三個 1024×1024 主檔，各尺寸由 Xcode 產生。
- **Tripline 決策**：Android 8 以上用 adaptive icon（`mipmap-anydpi-v26/ic_launcher.xml`）：底層是單色 `@color/ic_launcher_background`（`#8A6038`）、前景為透明底的奶油白圖形、`monochrome` 供 Android 13 主題圖示；圖形縮放置中並落在安全區（66dp／108dp 的圓）內。傳統 `mipmap-*/ic_launcher.png` 保留給舊版 Android，以 Default 版本縮放覆蓋，不引入額外的啟動圖示框架。
- 所有 PNG 必須是正方形、正確像素尺寸且**不含 alpha**。

木棕 `#8A6038` 就是 GLOSSARY.md 定義的淺色 tint（品牌柔褐，全產品單一值）；App Icon 是它唯一以「大面積填色」出現的地方，App 內一律只上前景。Dark 變體的圖形色沿用同一個值，不另用深色 tint `#D0A576`；Tinted 變體是給系統上色的灰階稿，不含品牌色。

換色用 `tool/recolor_app_icon.swift`（macOS 內建 swift）：`bg` 換 Default 底色、`glyph` 換 Dark 圖形色，抗鋸齒邊緣會一併重混；Android 五種密度由 Default 主檔以 `sips -z <px> <px>` 縮放（48／72／96／144／192）。守門測試是 `test/docs/app_icon_brand_tint_test.dart`。

Android adaptive 的前景與 monochrome 圖層用 `tool/gen_android_adaptive_icon.swift` 由 iOS Default 主檔重產（同一套混合比例反推，混合比例當 alpha；各密度 108／162／216／324／432px 的 PNG，放 `mipmap-*dpi/ic_launcher_foreground.png`、`ic_launcher_monochrome.png`）。選 PNG 而非 vector drawable，是因為圖形的唯一來源是點陣主檔、沒有向量原稿，手描向量會讓兩平台的構圖漂移。`tool/preview_android_adaptive_icon.swift` 輸出圓形／圓角方形遮罩預覽（`docs/qa/android-adaptive-icon-preview.png`），那是靜態模擬遮罩，不是啟動器實拍。守門測試是 `test/docs/android_adaptive_icon_test.dart`（底層色、三個圖層資源、安全區）。web 圖示以同一份 iOS 主檔為準。

## 17. Motion 與 haptics

- **HIG 必須**：navigation、sheet、menu、tab 與鍵盤使用系統節奏。
- **Tripline 決策**：自訂動畫只用於 Day、POI、內容狀態與排序回饋。
- **HIG 必須**：Reduce Motion 開啟時取消位移、縮放與彈性動畫，改為直接切換或短淡入淡出。
- **Tripline 決策**：haptic 只用於 tab／Day 選取、拖拉關鍵點、送出完成、警告與 destructive confirmation。
- **HIG 必須**：一般按鈕、捲動與每次輸入不觸發 haptic。
- **HIG 必須**：動畫不得阻擋操作，也不得作為唯一狀態提示。

## 18. Accessibility release gate

以下任一失敗都阻擋 release：

- 全部互動控制至少 44×44pt，並有足夠間距。
- VoiceOver reading order、label、value、hint、selected、expanded 與 destructive 語意正確。
- Voice Control 名稱可對應可見 label。
- Switch Control、Full Keyboard Access、外接鍵盤與 pointer 可完成核心流程。
- 支援 Dynamic Type、Bold Text、Increase Contrast、Reduce Motion（`MediaQuery` 均可偵測），以及 Reduce Transparency（**Flutter 沒有這個 flag**，一律走 `AppAccessibilityScope.reduceTransparencyOf(context)`；用 `MediaQuery` 找它 = 違反）。
  Differentiate Without Color 與 Button Shapes **Flutter 偵測不到**（`MediaQueryData` 只有 `accessibleNavigation`／`invertColors`／`highContrast`／`onOffSwitchLabels`／`disableAnimations`／`boldText`），因此不列為可稽核項；等效要求由下面「不只靠顏色」那條承擔。
- focus 不被固定 Header、鍵盤、tab bar、sheet 或 POI accessory 遮住。
- 拖拉與 swipe 都有不依賴手勢的替代 action。
- 地圖標記、Day、路線、錯誤與選取不只靠顏色。

參考：[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)。

## 19. 驗收矩陣

### 19.1 自動驗收

與 CI（`.github/workflows/mobile.yml`）一致，逐項對得上：

- 格式：`git ls-files -z '*.dart' | xargs -0 dart format --output=none --set-exit-if-changed`。**不要簡寫成 `dart format .`** —— 會撞到 `build/` 的 Gradle 產物。
- `flutter analyze --no-fatal-infos` 零 error／warning（`:59`）
- `flutter test` 全綠 —— 跑**整個** `test/`，不挑檔（`:67`）
- HIG 十態矩陣：`test/flows/hig_regression_matrix_test.dart` 的 Light／Dark ×（一般字級、2× 字級、Reduce Motion、Increased Contrast、Reduce Transparency），於 390×844 驗證幾何與行為。**新增 chrome 元件要進這支測試。**
- 畫面證據集：`test/flows/app_owned_release_flow_artifacts_test.dart` 產出 14 畫面 × 10 態 = 140 張 PNG 到 `build/test-artifacts/app-owned`，供人眼比對。**repo 裡沒有 golden 基準檔**（無 `matchesGoldenFile`），所以 golden regression 不是必過項；新增 root 畫面要進 `expected` 集合。
- 新畫面的 widget test 至少覆蓋 320×568 與 `TextScaler.linear(2)` 以上（範圍分散在各畫面測試，不集中於單一支）

### 19.2 手動驗收

- iPhone compact、iPhone landscape、iPad regular、iPad split view。
- Android phone 與 Android tablet 使用相同 iOS HIG 視覺。
- Light／Dark、Increase Contrast、Reduce Transparency、Reduce Motion、Bold Text。
- VoiceOver、Voice Control、Switch Control、Full Keyboard Access、pointer 與外接鍵盤。
- 鍵盤、safe area、旋轉、sheet、tab state restoration、edge-back。
- 聊天、切換行程、Day、日期／時間 picker、拖拉排序、地圖、POI、收藏、Account 與全部不可復原刪除流程。
- 一般動作選單逐入口對照使用者參考圖：清單見 [1.4.1 遷移紀錄的選單入口覆蓋清單](docs/liquid-glass-1.4.1-migration.md#選單入口覆蓋清單314316)。
- Liquid Glass 材質、PlatformView 共存、效能與 raster jank 必須以真機驗證；widget test 與 simulator 只能作幾何、內容及操作證據，不能代替材質驗收（ADR-0001／#303）。

## 20. 來源階層與實作落差

UI 規範的來源階層，由高到低：

1. [`docs/adr/`](docs/adr) —— ADR 記錄的是決策當下的取捨與被拒方案，且會標註更正史。與本文件衝突時**以 ADR 為準**（例：導覽 chrome 的膠囊分組見 [ADR-0004](docs/adr/0004-neutral-selection-surface-with-tinted-foreground.md)）。
2. 本文件。
3. [GLOSSARY.md](GLOSSARY.md) —— 只定義語彙，不定義規範；但本文件用到的名稱必須與它一致。

`code-review` 的 Standards 軸同時讀 [`CODING_STANDARDS.md`](CODING_STANDARDS.md) 與本文件。**UI 條文不重複維護**：刪除動線（§12）、Accessibility release gate（§18）、驗收矩陣（§19）只寫在本文件；`CODING_STANDARDS.md` §UI 規範不複述，只補上本文件沒有的動作動詞圖示與顏色對照表。

若實作或測試與本文件衝突，以本文件為準並建立 migration work，不得靜默保留舊規則 —— 除非該項已有 ADR 明文推翻。

- **Tripline 決策（健檢報告沒更新，#297 D）**：請求已終結、報告仍是 pending 時，文案不斷言「已停止」或「失敗」——工單可能其實完成、只是報告表這次讀不到。標題用「報告暫時沒有更新」，內文說明「健檢已結束但報告還沒讀到」，並提供「稍後再開」與「重新健檢」兩條出口；確定失敗（報告狀態 failed）才用「健檢失敗」。
