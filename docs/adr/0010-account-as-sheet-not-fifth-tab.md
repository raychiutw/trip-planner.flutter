---
status: accepted, partially superseded by ADR-0022
---

> 註（2026-12-20）：「root branch 固定四個」已由 [ADR-0022](0022-five-root-tabs-with-expense.md) 取代：root tab 加入分帳，變成五個。帳號走 sheet、不占 root tab 的決定照舊。

# 帳號走 sheet,不占第五個 root tab

P0 的 shell 是**五個** root branch(`1106e18`「5-tab shell/router」),第五個就是 `/account`。
`1bdf683`(finalize HIG four-tab experience)把它拿掉,#96 的 contract 階段再清掉殘留的
第五 branch dead code。現在 `StatefulShellRoute.indexedStack` 底下只有四個
`StatefulShellBranch` —— 聊天、行程、地圖、收藏(`lib/app/router.dart:334`、`:346`、
`:441`、`:454`)。

決定:root branch 固定四個,Account 從內容頁 Header 的 44pt `person.crop.circle` 開啟一個
**自帶 Navigation Stack 的 sheet**(`DESIGN.md:98`)。`/account`、`/settings/*` 與
`/developer/apps*` 這些 deep link 不再是獨立畫面,而是經 `accountSheetAlias` 轉成目前位置的
`?account=<page>` query(`lib/app/router.dart:47`、`:131`–`:180`),由 shell 在**目前
branch 上**開出對應的 sheet 頁面。

理由不是「tab 不夠放」,而是 Account 與其他四個 tab 不是同一種東西。聊天 / 行程 / 地圖 /
收藏是同一份行程資料的四個面向,使用者在它們之間**橫向切換**,各自的 Navigation Stack、Day
與捲動位置值得長期保留;Account 是低頻的、與「現在在哪個行程哪一天」完全無關的離場動作,
進去就該從根頁開始。把它塞進 tab bar 等於讓底部那條列同時承載「切換內容」與「離開內容」兩種
語意,也違反 `DESIGN.md:41`「tab bar 只負責頂層導覽」。

## Considered Options

**第五個 root branch(做過,已拿掉)** —— P0 真的實作過,不是紙上評估。實際用起來的問題是
`StatefulShellBranch` 的核心價值 —— 保留 Navigation Stack —— 對 Account **是負值**:上次停在
「已連結的應用程式」子頁,下次點頭像會直接回到那一頁,而不是帳號根頁。更關鍵的是,從任何一個
tab 進 Account 就等於**離開了那個 branch**,`navigationShell.currentIndex` 指向 Account,原本
那顆 tab 的選取態消失;要「看完帳號回到原本的位置」得額外記一份「我從哪來」的狀態,而那正是
branch 機制本來要幫忙省掉的東西。占掉四分之一的常駐 tab 寬度換來這些,不划算。

**push 到目前 branch 的 Navigation Stack** —— 拿掉第五 branch 之後最省事的替代:Header 直接
`context.push('/account')`,不占 tab、不用 sheet。被拒的原因是 Account 會變成該 branch 歷史的
一部分 —— 切到別的 tab 再切回來,回到的是 Account 而不是原本的內容頁;而同一份 Account 會在
四個 branch 各自累積一份 stack。deep link 也沒有答案:冷啟動打開 `/settings/sessions` 時,該
push 到哪一個 branch 上?

**shell 外的獨立全頁 route** —— 這其實是 `1bdf683` 當下的中間狀態(`/account` 被移到
`StatefulShellRoute` 外面當一般 `GoRoute`)。問題是 shell 外意味著整個 `indexedStack` 被蓋掉:
root tab bar 消失、四個 branch 的 element 全數卸載。捲動位置、表單輸入與未送出的聊天草稿都是
靠 branch element 常駐才活著的,離開一趟 Account 就全沒了。這正好撞上
`DESIGN.md:105`「關閉 Account sheet 後回到原頁,保留 Day、捲動位置、表單與未送出的聊天草稿」。

**每個設定子頁各自開一個 modal** —— 不共用 Navigation Stack,一頁一個 sheet。被拒是因為
Account 的 deep link 有兩層深的(`/settings/developer-apps/new`):沒有共用 stack 就沒有中間層
可以返回,使用者關掉「新增」之後會直接回到內容頁,而不是開發者應用程式清單。現行做法是把它
展開成兩層 push(`lib/features/account/account_sheet.dart:57`–`:60`)。

## Consequences

### 2026-09-09 補充：Liquid Glass 1.4.1（#309）

compact sheet 的高度、圓角、margin 與拖曳交接改採公開
`GlassModalSheetScaffold` 預設，不再維持舊 93% 外觀。固定 sheet 只給
`{large}`，避免同位置的兩個 detent 阻止內容捲動。regular 仍維持最多
560×720 的置中 form sheet，透過公開 `GlassContainer` 接手表面與裁切。
`Dialog` 僅提供置中、鍵盤避讓與 route；不再畫舊填色或陰影。

沒有改用 `GlassSheet.show`：它的內容捲動與固定留白不適合承載目前有界的
Navigator；為它反推私有高度會重新引入 workaround。regular 也不改為手機
底部 detent。這是保留既有幾何的薄組裝，不是另一套材質 renderer。

sheet 的 Navigator 與 child identity、來源頁面狀態仍保留。compact 的拖曳／
外點與系統返回共用既有處理：先詢問內層 Navigator；它處理了返回或未儲存
確認時，外層 sheet 不關閉。明確 Close 仍能直接關閉整個乾淨的 sheet，
有未儲存保護時則由既有 navigation scope 先處理確認，不改變深連結回程。

Reduce Motion 另保留薄整合：1.4.1 的 snap spring 未讀取系統設定，
App 在公開 `progressListenable` 的 Ticker frame 以 `currentState` 與
`snapToState(animate: false)` 完成套件已選定的目標。直接拖曳與 Flutter
pointer resampling 的 timer／post-frame 不受影響；不重算 detent、速度或物理。
公開 `interactionScale`／`stretch` 在降低動態效果時關閉裝飾縮放與伸縮，
一般態讀取套件公開建構子的預設。此排程整合隨 Flutter／套件升級需重新驗證，
目前以實際放手座標、medium／large、focus／旋轉與關閉保護測試守住行為。
旋轉時等 `MediaQuery` 的尺寸更新，再由同一公開 controller 重取目前目標，
避免 metrics 通知與 inherited data 的更新時差留下舊尺寸的停留位置。

真正 push 的 dirty 子頁同意捨棄後，guard 必須等該 frame 完成，讓
`PopScope.canPop` 更新，再呼叫 `maybePop()`；否則仍讀到上一個禁止返回
狀態。這是 widget 更新時序的同步，不使用固定延遲，也不改寫 Close／Back
分流。公開操作測試涵蓋修改、提交中禁止返回、重複確認去重、取消保留草稿，
以及拖曳／系統返回後只捨棄一次就回到上一頁、保留外層 sheet。

### 2026-09-11 更正：large 高度改由 safe area 推導（#317）

上一節「高度採套件預設」只保留到 #317：對照使用者提供的 Apple Music 帳號
影片，套件寫死的 90pt 頂部 inset 會比參考在狀態列下多留 20pt 以上（依機型狀態列高度而異）。
現在 compact 的 large 停留高度以公開 `fullSize` 傳入
`appSheetLargeHeight`（`MediaQuery.sizeOf` 高度減去 `paddingOf.top + 8`），
與浮動 header 同一道溝槽；圓角、margin、材質與拖曳交接仍是套件預設，
regular 的 560×720 form sheet 不受影響。

### 2026-09-11 更正：深色 sheet 走 elevated 層級（#319）

#317 對照參考影片後採實色語意 `surface`，但 iPhone 14 Pro／iOS 16.6 真機（`a5e44f9`）
的深色畫面顯示 base 黑 sheet 落在黑頁面上沒有可辨識邊界；參考影片是 `#1C1C1E`
的 elevated 深灰面板，grouped 卡片再高一階。iOS Dark Mode 本來就分 base／elevated
兩組背景給疊在內容之上的層。現在 `_AppContentSheet`／`_AppScreenSheet` 的 Theme 與
compact `expandedColor`、不透明降級都用 `AppTheme.elevated`（深色 surface 三階整體上移
一階，淺色不變），畫面程式仍只取 `colorScheme`，導航、尺寸與關閉保護不動。
修正後真機證據待下一輪重取。

### 2026-12-24 更正：sheet 與頁面同一組色票（#767）

新底色（`DESIGN.md` §4.3）的深色頁面不再是純黑，卡片也固定高一階，#319 的
elevated 補償不再需要。`AppTheme.elevated` 移除；sheet 底色是 `surface`、卡片是
`surfaceContainerLow`，由 `tpSheetGlassSettings` 統一成不透明。

- **改回第五 tab 不是加一個 branch 而已**,要同時動 shell 結構與所有 deep link ——
  `/account`、`/settings/*`、`/developer/apps*` 十餘條 alias 都由
  `lib/app/legacy_aliases.dart` 的 `accountAliases` 資料表轉成來源頁上的
  `?account=<page>`；shell 端靠 `accountPage` / `accountReturnLocation` 兩個參數接手。

- **sheet 內只有一個 `Navigator`**(`sheetNavigatorKey`,`lib/app/adaptive.dart:763`),compact
  的近滿版 sheet 與 regular 的置中 form sheet 共用同一顆。設定子頁在同一個 stack push
  (`lib/features/account/account_sheet.dart:37`–`:45`),所以**返回只回上一層,關閉才離開整個
  Account**。系統返回手勢也照這個層級:先 `maybePop()` sheet 內的 navigator,沒得 pop 才輪到
  關閉 sheet(`lib/app/adaptive.dart:783`–`:787`)。新增設定子頁時要走這個 stack,不要另外開
  modal,否則返回層級會斷掉。

- **原 branch、Day、捲動位置、表單與聊天草稿不因開關 sheet 重建 —— 這條不變式是 sheet 方案的
  成立條件,不是附帶好處。** 實作上它由「sheet 疊在 shell 之上、不取代 shell 內容」保證:
  `navigationShell` 包在常駐的 `KeyedSubtree`(`lib/features/shell/app_shell.dart:99`–`:104`),
  deep link 觸發器 `_AccountSheetDeepLink` 只是掛在同一個 `Column` 裡的零尺寸 widget
  (`:107`–`:111`)。任何把 Account 改成蓋掉 shell 內容的實作(包含改回 branch)都會破壞它,
  改動前先確認這條還守得住。

- **同一條 `/account` 在不同 branch 開,回程位置不同。** 呼叫 alias 時以
  `account_origin` query 帶入來源 shell URL；`accountSheetLocation` 只接受站內
  shell 內容頁，並在目標 URL 保留來源。關閉時 `withoutAccount` 去掉帳號相關 query 回原位。
  未帶合法來源的外部深連結回 `/trips`。Account 沒有自己的「首頁」,
  它永遠是某個位置上的一層覆蓋。
