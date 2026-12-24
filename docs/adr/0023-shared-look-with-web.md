---
status: accepted
---

# 外觀與 iPad 版面和 Web 共用一套

owner 於 2026-12-24 操作原型（raychiutw/trip-planner#1911）後定案。完整取捨見 Web 的 ADR-0022；這裡只記 App 特有的兩個改變。

## Decision

- **不再使用系統動態底色**：頁面、卡片、文字與分隔線改用和 Web 相同的暖色，淺色與深色都沒有純白、純黑與漸層。取代 `DESIGN.md` §16.1 原本「不維護暖白／暖褐完整自訂 palette」。
- **iPad 的導覽改為側欄**：regular width 由頂部 tab bar 改成側欄、主區、右欄。五個 root tab 的內容與順序不變（[ADR-0022](0022-five-root-tabs-with-expense.md)）；版型仍由可用寬度決定（[ADR-0009](0009-universal-ios-hig-width-driven-layout.md)）。

## Considered Options

**維持系統底色** —— 深色、提高對比由系統處理，但和 Web 看起來像兩個產品，owner 不採用。

**iPad 維持頂部 tab bar** —— HIG 的預設形式，但和桌機 Web 版面不同，編輯時也不能同時看時間軸。HIG 同樣允許使用側欄。

## Consequences

- 深色、提高對比與降低透明度的色值由 App 自己維護，對比要有測試守住。
- 地圖圖磚維持淺色，不受影響。
