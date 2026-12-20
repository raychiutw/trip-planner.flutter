---
status: accepted
---

# root tab 改為五個，加入分帳

部分取代 [ADR-0010](0010-account-as-sheet-not-fifth-tab.md) 的「root branch 固定四個」。ADR-0010 其餘決定（帳號走 sheet、不占 root tab、deep link 轉成目前位置上的 `?account=`）照舊。對應 web 的 ADR-0017；決定來源是分帳 spec trip-planner#1827 與原型 trip-planner#1828 的 owner 確認，實作是 trip-planner#1853。

## Decision

- root tab 是五個，順序：**行程／地圖／分帳／收藏／Bot**。表格只有一份（`lib/app/root_tabs.dart` 的 `RootTab`），router branch、tab bar、焦點順序都從它產生。
- 分帳 tab 跟地圖一樣依目前行程顯示（共用 `CurrentTripShell`）：`/expense` 顯示目前行程，`/expense?tripId=` 指定行程；從分帳換行程後，行程與地圖 tab 停在同一趟。沒有行程時顯示建立行程的引導。tab 永遠存在，不因權限、空狀態或載入失敗隱藏。
- 字符是 `CupertinoIcons.arrow_right_arrow_left_circle_fill`，兩態相同，靠 tint 區分。
- 最大字級採 T3：標籤字級封頂 1.35 倍；字級被封頂時，長按 tab 出現放大提示（Large Content Viewer），放開時切到該 tab。

## Considered Options

**放進行程頁的選單** —— 分帳會變成行程詳情的子頁，失去「隨時看我欠誰多少」的一步入口，也不能跟著目前行程在 tab 間橫向切換。

**最大字級照字級放大（T1）** —— 原型在 320pt 寬、最大字級時五個標籤擠在一起、超出各自的可點區，不採用。

**最大字級只留圖示** —— 原型比較過，失去標籤後要靠長按才看得出是哪個 tab，owner 選 T3。

## Consequences

- 每格寬度變窄：320pt、最大字級靠封頂維持標籤完整可讀與 44pt 觸控區，`test/features/shell/root_tab_alignment_test.dart` 守住。
- ADR-0010 理由裡「Account 與其他四個 tab 不是同一種東西」改讀為「與其他 root tab」；分帳是依行程的內容面向，跟帳號這種離場動作不同，所以加分帳不代表帳號也該回到 tab。
- 帳號 deep link 的回程測試改為逐一跑 `RootTab` 表格，第五個 tab 自動涵蓋。
