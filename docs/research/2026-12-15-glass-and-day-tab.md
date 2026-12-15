# 玻璃效果偏弱與行程頁 Day tab 蓋住卡片：Flutter 與 web 根因研究

查核日期：2026-12-15（Asia/Taipei）。Flutter 基準：`3b96e3f311900d06794e2dcf43bb4c4efabe1986`（`0.45.2+90`，`liquid_glass_widgets 1.4.1`，CI Flutter `3.44.7`）。web 基準：[raychiutw/trip-planner](https://github.com/raychiutw/trip-planner) `3f2c2d32c34cf43d393e136462297e3fb374b828`（`2.57.139`）。

這份是研究筆記，沒有改程式、沒有升級 dependency，也沒有實際執行 Flutter App。Flutter 的結論來自原始碼、套件原始碼，以及業主兩張 iPhone 深色模式截圖的幾何比對。web 用 Playwright 在 4317 port 實際量測（沒有用 3000），細節見 §4。「建議」是工程判斷，所有參數都要經過真機驗收才算數。

## 1. 結論

1. **Day tab 疊字的根因是定位，不是缺少 top padding。** 行程頁的 Day selector 是 `pinned: true` 的 `SliverPersistentHeader`，內容捲動時會從它下面穿過。問題在於它後面沒有任何遮蔽：頂部帶狀遮蔽刻意停在 selector 的上緣，selector 本身又是 blur σ=4、白 8% 的透明玻璃，所以「機場接送」幾乎原樣透出來，和「Day 2」疊在一起。靜止時（scrollOffset 0）header 有保留自己的高度，不會重疊；只有往下捲才會出現。見 §2.2。
2. **玻璃「看起來像灰色光暈」主要是設定與幾何問題，不是套件做不到。** 有兩個來源：
   - 共用玻璃還在用 1.4.1 的 classic 深色主題：blur σ=4、glassColor 白 8%。
   - 上下帶狀遮蔽的 `ProgressiveBlur` 與 `soft` 淡出，在膠囊所在的高度已經衰減到 σ≈4、遮蔽 α≈0.07。白色大字因此只被糊成半透明的灰團，正好出現在膠囊之間的空隙裡（截圖一頂部）。見 §2.1。
3. **沒有明顯「更好」的替代套件。** 現用的 `liquid_glass_widgets` 已出到 1.29.0，近 30 天下載約 18.8 萬，昨天才發布新版。它從 1.17.0 起提供以 iOS 26／27 實機校準的 `GlassThemeData.ios26()`／`ios27()` 預設，深色是 frost σ14、不透明度 0.85，比現行設定霧很多。這是最直接的升級路線，但 1.17.0 有 breaking change。原生 platform view 只有 iOS 26 才有真材質，Android 無法使用，overlay 與 tab 切換也都有已知限制，不適合整套換掉。見 §3。
4. **web 也有同一類問題，但比較輕微。** web 的 Day strip 是 `position: sticky`，不是 fixed，材質是 `blur(28px) saturate(190%)` 搭配深色 tint 0.52，膠囊內部的模糊是有效的。實測確認三件事：
   - titlebar 與膠囊之間有 8px 縫隙，膠囊兩側也沒有遮蔽，這兩處的內容都清楚透出。
   - 點 Day 跳轉後，Day 標題有 7.4px 被膠囊蓋住。原因是 `--day-strip-h: 37px` 低估了實際高度 45px。
   - `TripPage.tsx` 找的 `#stickyNav` 已不存在，對齊與 scroll-spy 的導覽高度實際上是 0。

   見 §4。

## 2. Flutter 根因

### 2.1 玻璃模糊弱、像灰色光暈

**使用的套件與材質參數**

| 項目 | 值 | 來源 |
|---|---|---|
| 套件 | `liquid_glass_widgets: 1.4.1`（固定版本） | [pubspec.yaml:63](../../pubspec.yaml#L63) |
| 主題 | `GlassThemeVariant.dark.copyWith(glowColors: …)`，沿用套件 classic 深色預設 | [main.dart:69-76](../../lib/main.dart#L69-L76) |
| 套件深色預設 | `blur: 4.0`、`glassColor: rgba(255,255,255,0.08)`、`saturation: 1.2`、`thickness: 10`、`lightIntensity: 0.7` | `liquid_glass_widgets-1.4.1/lib/theme/glass_theme_data.dart:306-317` |
| App 只改了邊緣光 | `fresnelStrength 0.5`、`lightIntensity ×0.35`、深色 `edgeAbsorption 0.3`；**沒動 blur 與 glassColor** | [tp_glass_surface.dart:166-204](../../lib/ui/tp_glass_surface.dart#L166-L204) |
| 媒體（地圖）上 | glassColor 改成黑 35% | [tp_glass_surface.dart:71-73](../../lib/ui/tp_glass_surface.dart#L71-L73)、[:196-203](../../lib/ui/tp_glass_surface.dart#L196-L203) |
| 選單 | 另設 blur 24，註解明寫「導覽玻璃預設 4–5 會讓後方標題字形穿透」 | [tp_glass_surface.dart:96-114](../../lib/ui/tp_glass_surface.dart#L96-L114) |

blur 怎麼畫出來：premium 路徑的 Pass 1 是 `ImageFilter.blur(sigmaX: blur, sigmaY: blur)`，見 `liquid_glass_widgets-1.4.1/lib/src/renderer/rendering/liquid_glass_layer.dart:512-524`。standard 路徑也走 BackdropFilter，見 `lib/widgets/shared/glass_effect.dart:925`。Flutter 的 `ImageFilter.blur` sigma 以 logical px 計算。σ=4 對 17–24pt 的粗體字只會讓邊緣變軟，字形仍然認得出來。專案自己的選單註解（上表）與 DESIGN §16.2 第 2 項都已經記錄過這個現象。[DESIGN.md §16.2](../../DESIGN.md)

**帶狀遮蔽為什麼在膠囊高度幾乎失效**

頂部帶狀遮蔽從螢幕頂端一路延伸到 `headerBottom + 8`。實作是 `GlassScrollEdgeEffect(soft)` 包住 `ProgressiveBlur(topToBottom)`，兩者都用套件預設值。來源：[tp_root_scaffold.dart:39-48](../../lib/ui/tp_root_scaffold.dart#L39-L48)、[:96-108](../../lib/ui/tp_root_scaffold.dart#L96-L108)、[:404-420](../../lib/ui/tp_root_scaffold.dart#L404-L420)。

- `ProgressiveBlur` 預設 `maxSigma 18`、`falloff 1.2`，sigma 依 `σ = 18 × (1 − g)^1.2` 遞減。來源：`progressive_blur.dart:70-72`、`shaders/progressive_blur.frag:53`。
- `soft` 淡出曲線是 alpha `[1.0, 0.70, 0.30, 0.04, 0.0]`，對應 stops `[0, .15, .45, .75, .92]`。來源：`glass_scroll_edge_effect.dart:468-471`。

以截圖機型（1206×2622 px，402pt 寬、@3x，safe area top 62pt）代入：

| 位置 | g（帶內相對位置） | 模糊 σ | 淡出 α |
|---|---:|---:|---:|
| 狀態列（y≈31） | 0.22 | ≈13.3 | ≈0.6 |
| 膠囊上緣與空隙（y≈70–97） | 0.49–0.68 | 7.8–4.6 | 0.27–0.10 |
| 膠囊中線（y≈102） | 0.72 | ≈3.9 | ≈0.07 |
| 膠囊下緣（y≈134） | 0.94 | ≈0.6 | 0 |

最強的遮蔽落在狀態列，那裡本來就沒有控制項；到了 header 膠囊與膠囊之間的縫隙，內容只被淡化 10–27%，模糊 σ 也只剩 5–8。截圖一 y≈200–290px（約 67–97pt）那排白色糊團，就是這段被「半糊半透」的卡片標題。底部帶狀遮蔽的方向相反（`bottomToTop`、`featherExtent 0`），最強處在 home indicator，tab bar 上緣幾乎清晰。截圖一的「JP · 5 天」就是在 tab bar 上緣清楚穿出。來源：[tp_root_scaffold.dart:113-130](../../lib/ui/tp_root_scaffold.dart#L113-L130)。

Apple 的定義正好相反：scroll edge effect 的作用是讓控制項保持清楚，而且在 pinned 內容與大量控制項的情況下應該更不透明。HIG Materials 說 "Scroll edge effects further enhance legibility by blurring and reducing the opacity of background content."；Scroll views 說 automatic 樣式 "provides a more opaque visual separation for top toolbars that contain a large number of controls, text that appears outside of Liquid Glass controls, and pinned table headers"，並提醒改用 soft 時要 "thoroughly test your interface to ensure your controls maintain legibility"。來源：[Materials](https://developer.apple.com/design/human-interface-guidelines/materials)、[Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views)。UIKit 的 `UIScrollEdgeEffect.Style.hard` 定義為 "A scroll edge effect with a hard cutoff and dividing line"（iOS 26.0+）。來源：[UIScrollEdgeEffect.Style](https://developer.apple.com/documentation/uikit/uiscrolledgeeffect/style-swift.class)。

**為什麼是「灰」**：深色玻璃的 glassColor 是白 8%，再乘上 saturation 1.2，等於在黑底上疊一層淺白膜。後方白字被 σ4–8 糊開以後，就變成灰色的暈。套件作者在 1.17.0 之後校準 iOS 26 深色時，改用「低 blur 0.6 + 寬 frost σ14、不透明度 0.85」的雙層模型。作者文件說 frost 是 "a blur far wider than [blur] that a copy of the lightly blurred content still shows through, so text under a control reads as pale ghosts"。來源：1.29.0 `lib/theme/glass_theme_settings.dart:141-154`、`lib/src/engine/liquid_glass_settings.dart:627-636`（[pub.dev 版本頁](https://pub.dev/packages/liquid_glass_widgets/versions)）。1.4.1 沒有 frost 參數，只有單一 blur σ4，所以後方內容不會被「雲」蓋住。

### 2.2 Day tab 蓋住第一張卡片

**結構**（[trip_timeline_screen.dart](../../lib/features/trip_detail/trip_timeline_screen.dart)）：

- `:884-894`：`SliverPersistentHeader(pinned: true, delegate: _DaySelectorHeaderDelegate(...))`。
- `:989-992`：`minExtent == maxExtent == topInset + extent`。靜止時 header 會佔住自己的高度，所以這不是「內容沒加 top padding」的問題。
- `:995-1012`：delegate 的 `build` 只有一個 `Stack`，裡面放一個 `Positioned(top: topInset)` 的 selector，**沒有任何背景、遮蔽或 scroll edge effect**。pinned header 一旦開始捲動，layout extent 會縮小，但 paint extent 不變，而且畫在後續 sliver 之上，所以卡片會從 selector 下方與上方的透明區域穿過。
- `:967-968`：`_selectorTop = headerBottom + 8`。這個值正好等於頂部帶狀遮蔽的下緣 `bandBottom`（[tp_root_scaffold.dart:39-48](../../lib/ui/tp_root_scaffold.dart#L39-L48)），註解明寫「chrome 不會被遮蔽層糊掉」。也就是說，selector 刻意放在遮蔽範圍之外，它後面的內容完全沒有被處理。
- `:938-965`、[tp_horizontal_selector.dart:56-65](../../lib/ui/tp_horizontal_selector.dart#L56-L65)：selector 高度 `max(44, 行高+10) + 4 = 48`，下方再加 16pt 間距，實際位置是 y 142–190pt。截圖二 selector 位於 y≈420–560px，即 140–187pt，兩者吻合。

**selector 的材質**：`TpNavigationGlassSelector` 用 `GlassSegmentedControl.scrollable`。非媒體背景時，`backgroundColor` 是 `null`，只有在提高對比或降低透明度時才給不透明底，見 [tp_glass_surface.dart:248-254](../../lib/ui/tp_glass_surface.dart#L248-L254)、[:378-417](../../lib/ui/tp_glass_surface.dart#L378-L417)。結果軌道就是同一份 σ4、白 8% 的導覽玻璃，「機場接送」在 σ4 下仍可辨識，於是和「Day 2」字樣疊在一起。對照之下，地圖上的同一個元件有 70% 中性底（`tpMediaControlBackground`，[:75-81](../../lib/ui/tp_glass_surface.dart#L75-L81)），所以地圖頁比較不會出現這種疊字。

**跳轉位置是正確的**：`_scrollToDay` 會把 Day 標題對齊到 selector 下方，見 `:846-849`，所以點 Day 跳轉時不會蓋到標題。問題只發生在手動捲動、卡片進入 selector 下方的過程中，截圖二就是這個狀態（Day 1 標題已捲出畫面，第一張卡片的標題正在 selector 下方）。

**是否 ADR／DESIGN 已決策**：DESIGN §8 規定「Day selector 固定在 inline Header 下方的內容頂部」並採用套件公開的 `GlassSegmentedControl.scrollable`，見 [DESIGN.md §8](../../DESIGN.md)。但沒有任何條文規定 selector 後方不得遮蔽，所以補上遮蔽並不違反既有決策。

## 3. Flutter 候選方案比較

版本與下載數取自 pub.dev API 的 `latest`／`score`（2026-12-15 快照），維護訊號取自 GitHub API 的 `pushed_at`／`archived`。下載數是 pub 取得次數，不代表 App 數量。[2026-09-09 選型研究](2026-09-09-flutter-liquid-glass-options.md)的盤點方法相同，本節只更新數據，並針對「模糊弱」與「Day tab 遮蔽」重新評估。

| 方案 | 最新版本／日期 | 30 天下載／likes | Impeller 相容性 | 效能 | Android | 維護 | 對本問題的判斷 |
|---|---|---|---|---|---|---|---|
| **A. 現用 `liquid_glass_widgets` 1.4.1 調參** | 1.4.1（已固定） | — | premium 需 Impeller（`isShaderFilterSupported`），否則降為 standard／minimal（`adaptive_glass.dart:249-262`） | 不增加 pass；把 blur σ 調大，BackdropFilter 成本也跟著上升（[BackdropFilter API](https://api.flutter.dev/flutter/widgets/BackdropFilter-class.html)："relatively expensive, especially if the filter is non-local, such as a blur"） | 同一份 Dart 程式；Android API 29+ 且支援 Vulkan 時走 Impeller，否則用 OpenGL（[Impeller](https://docs.flutter.dev/perf/impeller)） | 不需要動版本 | **短期可行**。Day tab 與帶狀遮蔽的問題是幾何與參數造成的，在 1.4.1 就能修 |
| **B. 升級 `liquid_glass_widgets` 1.29.0 並採用 `GlassThemeData.ios26()`／`ios27()`** | 1.29.0／2026-12-14 | 187,532／409 | 同上；Flutter ≥3.41，CI 為 3.44.7，符合 | 作者宣稱 1.24 起 iPhone 16 Pro 跑 120Hz（作者數據，**本專案未實測**） | 宣稱六平台；1.25.1 修過 Adreno 830 Vulkan 問題（CHANGELOG） | repo 未封存，2026-12-15 有 push，6 個 open issue | **中期首選**。frost 雙層模型最接近 Apple「regular 糊化並調整亮度」的描述。1.17.0 起預設改為 ios27、indicator 預設改變、tab bar 尺寸改變，屬 **breaking**，#319 的光學調校要重驗 |
| C. `liquid_glass_renderer` | 1.0.0-dev.3／2026-11-27 | 33,515／914 | 完整玻璃需要 Impeller 與 Flutter GPU，否則降為 FakeGlass | 作者寫明 experimental，單一 layer 最多 16 個 shape | 列為已測平台（SDR glint） | 56 個 open issue | **不建議**。需要 Flutter ≥3.47，CI 版本不符，而且只提供底層材質，不含導覽元件 |
| D. `liquid_glass_easy` | 5.2.0／2026-11-02 | 34,068／298 | Impeller 讀 live backdrop，Skia 走 capture 路徑 | 作者提醒 blur 超過約 7 就不像真正的 backdrop blur；Skia 下 tab bar 要捕捉兩次 | 支援 | 2026-11-02 有 push | **不建議**。換套件無助於遮蔽問題，作者也不建議把 lens 放在捲動內容中 |
| E. 原生 platform view：`cupertino_native_better`（UIKit／iOS 26 `UIGlassEffect`） | 2.24.0／2026-12-14 | 27,846／104（pub points 0） | 與 Impeller 無關，是原生 UIView 走 hybrid composition | Platform view 本身有額外成本（[iOS platform views](https://docs.flutter.dev/platform-integration/ios/platform-views)："come with performance trade-offs"） | **Android 與 web 退回 Cupertino 元件**，沒有玻璃 | 2026-12-14 有 push，1 個 open issue | 只有 iOS 26 才有真材質，iOS 15–25 退回 Cupertino 元件。須註冊 `CNTabBarRouteObserver`，sheet 蓋住時會重建 view。與 ADR-0009「Android 共用 iOS 26 視覺」衝突 |
| E'. `native_liquid_glass` | 0.3.2／2026-11-30 | 5,495／18 | 同上 | 作者建議每個畫面只放 1–2 個 platform view，而且會影響整個畫面 | **完全不畫、不佔版面** | 有發布 | 同一 route 內切 tab 時會「flash a flat dark tone」，需要手動 suppress，與 root tabs 直接衝突 |
| F. 純 `BackdropFilter`（或套件的 `GlassQuality.minimal`） | Flutter SDK | — | Skia 與 Impeller 都支援 | 最便宜；可用 `BackdropGroup` 合併多個 blur（API 文件："The engine will perform only one backdrop blur"） | 外觀一致 | 隨 SDK 維護 | 沒有折射與高光，比較像 web 的毛玻璃。可作為 selector 底或低階機的降級，不建議取代整套 |

Apple 官方材質：`UIGlassEffect` 是 "A visual effect that renders a glass material."，iOS 26.0+，提供 `tintColor`、`isInteractive`（[UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)）。Flutter 官方 Cupertino 仍未支援 Liquid Glass，[flutter/flutter#170310](https://github.com/flutter/flutter/issues/170310) 截至 2026-11-22 仍是 open。iOS 上 Impeller 是唯一 renderer（[Impeller](https://docs.flutter.dev/perf/impeller)："the only supported rendering engine on iOS"）。

## 4. web 檢查（React）

### 4.1 玻璃參數

| 項目 | 值 | 位置 |
|---|---|---|
| 共用 tab／titlebar／Day strip 材質 | 淺色 `rgba(255,255,255,0.42)`、深色 `rgba(28,28,30,0.52)`；`blur(28px) saturate(190%)` | `css/tokens.css:339-340`、`:366-368` |
| Day strip | `background: var(--tabbar-tint); backdrop-filter: var(--tabbar-filter)` | `css/tokens.css:1588-1616` |
| Compact titlebar | 同一組 token，sticky top 0 | `css/tokens.css:1895-1914` |
| `.tp-glass` module | 預設 88% 底色 + `blur(20px)` | `css/tokens.css:2262-2275` |
| 降低透明度 | `--tabbar-filter: none`，改用不透明底 | `css/tokens.css:2288-2296` |

依 MDN，`blur()` 的參數是 "the value of the standard deviation to the Gaussian function"（[blur()](https://developer.mozilla.org/en-US/docs/Web/CSS/filter-function/blur)），所以 web 的 σ=28px 約為 Flutter 導覽玻璃 σ=4 的 7 倍。`backdrop-filter` 只處理 "pixels painted behind an element, up to the nearest ancestor that is a backdrop root"，元素本身必須是半透明才看得到效果；它是 Baseline 2024（[backdrop-filter](https://developer.mozilla.org/en-US/docs/Web/CSS/backdrop-filter)）。web 這套參數本身沒有「模糊弱」的問題。

### 4.2 Day strip：sticky，同類遮蔽問題較輕

- `DayNav` 的 class 是 `tp-map-day-tabs tp-map-day-tabs--sticky`，`id="navPills"`（`src/components/trip/DayNav.tsx:66-70`）。
- 定位是 `position: sticky; top: calc(var(--titlebar-h) + 8px)`（`css/tokens.css:1706-1713`），**不是 fixed**。寬度為 `fit-content`（`:1594`）。

Playwright 實測（Chromium Pixel 7 與 WebKit iPhone 15 Pro、深色模式；`vite preview --port 4317` 搭配 repo 內的 `tests/e2e/api-mocks.js`；探針放在 session scratchpad 的副本中，沒有加入 repo）：

| 量測 | 結果 |
|---|---|
| titlebar（compact）| top 0、高 56 |
| Day strip | top 64、高 **45**、左右各留約 28–30px（膠囊不滿版） |
| 56–64 的縫隙 | `elementFromPoint` 取到的是 `.tp-hero`，表示內容清楚透出，沒有任何遮蔽 |
| 膠囊左側 | 取到 `.tp-page`，同樣沒有遮蔽 |
| 點 Day 2 之後 | `#day2` 的 `scroll-margin-top` 是 102px，Day strip 下緣在 109px，**Day 標題被蓋住 7.4px** |

Chromium 截圖顯示，膠囊內的內容有被糊掉，但縫隙與膠囊下緣附近的「行程／4 個停留點」「首里城」仍然清楚。和 App 是同一類問題：pinned chrome 後面沒有完整遮蔽。不過 web 的膠囊內部有 σ28 撐著，所以沒有 App 那種「字疊字無法辨識」的程度。

**另外兩個 web 缺陷：**

1. `--day-strip-h: 37px`（`css/tokens.css:223-226`，註解寫「min-height 36 + 1 border」）與實際的 45px（加上 margin 6/8）不一致，造成 `--anchor-scroll-margin` 少算。
2. `TripPage.tsx:662` 與 `:688` 用 `document.getElementById('stickyNav')`，但 DOM 裡只有 `#navPills`：
   - 對齊 effect（`:659-670`）找不到元素，而且它要找的 `.day-header` 也已不存在（DaySection 現在用 `.tp-hero`，見 `src/components/trip/DaySection.tsx:204`），整段是死碼。
   - scroll-spy 的 `navH` 永遠是 0（`:686-691`），`computeActiveDayIndex` 的門檻少算了 sticky chrome 的高度（`src/lib/scrollSpy.ts:19`）。

**驗證限制**：Playwright 的 headless WebKit 不會畫出 `backdrop-filter`。最小重現頁 `CSS.supports` 回報為 true，截圖卻完全沒有模糊。所以 WebKit 截圖不能當作 iOS Safari 的材質證據，材質要用實機 Safari 確認；幾何量測（位置、遮蓋 px）則與 Chromium 一致。

## 5. 建議做法

### 5.1 Flutter

**第一步（不升級套件、可以先做）：修正 Day tab 遮蔽**

1. 讓頂部遮蔽涵蓋 pinned accessory。目前 `TpRootScaffold` 的頂部帶固定在 `headerBottom + 8`（[tp_root_scaffold.dart:47-48](../../lib/ui/tp_root_scaffold.dart#L47-L48)）。改法是提供一個公開 seam（例如 scaffold 參數或 InheritedWidget），讓有 pinned selector 的頁面（行程時間軸、行程地圖）把帶狀遮蔽的下緣延伸到 `selectorTop + selectorHeight + 16`。
   - 這類頁面依 HIG（pinned table headers）改用 `GlassScrollEdgeStyle.hard`。
   - 同時調整 `ProgressiveBlur`：`maxSigma 18 → 24`，`falloff 1.2 → 0.6`。σ(g) 改為 `24 × (1−g)^0.6`，在 g=0.72 處從 3.9 提升到約 11，在 g=0.9 處從 1.1 提升到約 6。
   - 數值是起點，需要真機目視確認。
2. selector 在非媒體背景時補上軌道底色，作為保險。`_TpNavigationGlassAppearance` 的 `dateSelector` 分支在非媒體時目前回傳 `null`（[tp_glass_surface.dart:248-254](../../lib/ui/tp_glass_surface.dart#L248-L254)）。建議比照媒體版，改用 `surfaceContainerLow` 70–85%；深色下即 `TpSystemColorsDark.secondary` 的 alpha 0.7–0.85。這是 ADR-0004「中性底」已核准的同一個語彙。
3. 補測試：`test/` 新增 widget 測試，把時間軸捲動一段距離後，斷言 selector 區域下方存在遮蔽層。沿用既有帶狀遮蔽測試使用的 `ValueKey('tp-root-header-band')` 這類公開 key。

**第二步（不升級套件）：讓帶狀遮蔽與玻璃真正壓住後方內容**

4. 頂部帶：`featherExtent` 從 8 改為 16–24，讓 header 膠囊整條落在高 α 區。套用第 1 項的 `maxSigma`／`falloff`。
5. 底部帶：`featherExtent` 目前是 0（[tp_root_scaffold.dart:121-129](../../lib/ui/tp_root_scaffold.dart#L121-L129)）。改為 16，並同樣調整 `maxSigma`／`falloff`，讓 tab bar 上緣不再出現清晰的穿字。
6. 導覽玻璃的 blur：在 `tpNavigationGlassSettings` 明訂 blur。深色建議從 σ4 起試 8（套件 minimal 預設註解寫「enough frosting to see shapes through」，見 `glass_theme_data.dart:344`），再試 12。選單已經用 24 作為上限參考。這會偏離 DESIGN §16.2「沿用套件公開預設」，**需要業主同意**，並要在 ADR-0004 補記錄。glassColor 維持白 8%，避免和第 4、5 項同時變動、無法分辨哪一項造成效果。

**第三步（中期）：升級到 1.29.0 並採用 ios26／ios27 預設**

7. 先在分支上把 `main.dart:69-76` 改成 `GlassThemeData.ios26()` 或 `ios27()`，只保留 glowColors。用 1.29.0 的 `GlassScaffold`／`GlassScrollEdgeEffect` 對照現有帶狀遮蔽。
   - 依 1.17.0 的 breaking 清單逐項回歸：indicator 預設、tab bar `iconSize 27.5`、`magnification 1.25`、sheet 圓角 38、premium 預設。
   - 重新量測 #319 的三項光學偏離（fresnel／lightIntensity／edgeAbsorption）是否還需要。
   - 驗收沿用 [1.4.1 遷移紀錄](../liquid-glass-1.4.1-migration.md)的切片與真機矩陣：iOS 26、iOS 16、Android Vulkan 與 OpenGL。

**不建議**：整套換成原生 platform view（方案 E／E'），也不建議換成 `liquid_glass_renderer` 或 `liquid_glass_easy`（理由見 §3）。如果業主想看 iOS 26 真材質，只建議在 iOS 26 上，針對 root tab bar 單點做原型，Android 與舊版 iOS 維持 Flutter 路徑。

### 5.2 web

1. **Day strip 改成滿版 sticky 底板**：在 `DayNav` 外面包一層滿版的 sticky 容器，`top: var(--titlebar-h)`，用 `padding-top: 8px` 取代目前的 `top + 8px`，讓縫隙由容器自己負責遮蔽。容器使用 `background: var(--tabbar-tint); backdrop-filter: var(--tabbar-filter)`，或是同一組 filter 加上 `mask-image` 由上而下的漸層（對應 Apple 的 soft scroll edge）。膠囊本身維持現有材質，但不再 sticky。不要用 `::before` 做底板，因為膠囊有 `overflow-x: auto`，pseudo 元素會被裁掉。
2. **修正高度 token**：把 `--day-strip-h` 改成實際值（45px，或由上面的容器高度決定）。`--anchor-scroll-margin` 至少要等於 `titlebar 56 + 8 + 45 = 109`，再加呼吸空間，建議 ≥117px。
3. **修正失效的 id**：`TripPage.tsx:662`、`:688` 的 `stickyNav` 改成實際的 id（`navPills` 或新容器的 id），並刪掉對 `.day-header` 的死碼對齊 effect。這樣 scroll-spy 的 `navH` 才是正確值。
4. **玻璃參數不需要變更**：`blur(28px) saturate(190%)` 與深色 tint 0.52 已經足夠。要用 iOS Safari 實機確認，headless WebKit 不能作為證據。
5. **驗證方式**：在既有的 `tests/e2e/day-tab-label.spec.js` 旁新增 spec，斷言 `navPills` 下緣 ≤ `#dayN` 的上緣，以及縫隙處的 `elementFromPoint` 不是內容元素。注意既有 `playwright.config.js` 寫死 3000 port，本機驗證要改用其他 port 另外設定。

## 6. 需要業主決定

1. **是否允許偏離「套件公開預設」**（DESIGN §16.2、#303）：調大導覽玻璃 blur 與帶狀遮蔽參數（§5.1 第 4–6 項）。或者略過這一步，直接進行 1.29.0 升級。
2. **Day selector 的遮蔽樣式**：
   - (a) 滿版 hard scroll edge（最接近 iOS 原生 pinned header）；
   - (b) 只給膠囊不透明度較高的軌道底；
   - (c) 兩者都做（建議）。
3. **升級時的外觀目標**：`GlassStyle.ios26` 或 `ios27`。兩者的 frost 強度不同，深色分別是 σ14／0.85 與 σ8／0.65。
4. **是否值得做 iOS 26 原生玻璃原型**：只限 root tab bar、只限 iOS 26。這會牽動 ADR-0001／ADR-0009 的跨平台一致原則。
5. **web 的 Day strip** 是否要和 App 一樣改成滿版底板（§5.2 第 1 項），或者只修高度與 id（第 2、3 項）。
6. **真機驗收資源**：iOS 26 實機（材質與效能）、iOS 16、Android Vulkan／OpenGL 各一台；web 需要 iOS Safari 實機。

## 來源

- 專案：[DESIGN.md](../../DESIGN.md)、[ADR-0001](../adr/0001-keep-liquid-glass-over-native-cupertino.md)、[ADR-0004](../adr/0004-neutral-selection-surface-with-tinted-foreground.md)、[ADR-0009](../adr/0009-universal-ios-hig-width-driven-layout.md)、[1.4.1 遷移紀錄](../liquid-glass-1.4.1-migration.md)、[導覽玻璃語意驗證](../navigation-glass-semantic-validation.md)、[2026-09-09 選型研究](2026-09-09-flutter-liquid-glass-options.md)
- 套件：[liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets)（[changelog](https://pub.dev/packages/liquid_glass_widgets/changelog)、[API](https://pub.dev/api/packages/liquid_glass_widgets)；1.4.1 原始碼取自本機 pub cache，1.29.0 取自 pub.dev archive）、[liquid_glass_renderer](https://pub.dev/packages/liquid_glass_renderer)、[liquid_glass_easy](https://pub.dev/packages/liquid_glass_easy)、[cupertino_native_better](https://pub.dev/packages/cupertino_native_better)、[native_liquid_glass](https://pub.dev/packages/native_liquid_glass)、[adaptive_platform_ui](https://pub.dev/api/packages/adaptive_platform_ui)（1.1.0 需要 Flutter ≥3.47）；GitHub API：[sdegenaar/liquid_glass_widgets](https://api.github.com/repos/sdegenaar/liquid_glass_widgets)、[whynotmake-it/flutter_liquid_glass](https://api.github.com/repos/whynotmake-it/flutter_liquid_glass)、[AhmeedGamil/liquid_glass_easy](https://api.github.com/repos/AhmeedGamil/liquid_glass_easy)、[gunumdogdu/cupertino_native_better](https://api.github.com/repos/gunumdogdu/cupertino_native_better)
- Flutter：[BackdropFilter](https://api.flutter.dev/flutter/widgets/BackdropFilter-class.html)、[Impeller](https://docs.flutter.dev/perf/impeller)、[iOS platform views](https://docs.flutter.dev/platform-integration/ios/platform-views)、[flutter/flutter#170310](https://github.com/flutter/flutter/issues/170310)
- Apple：[Materials HIG](https://developer.apple.com/design/human-interface-guidelines/materials)、[Scroll views HIG](https://developer.apple.com/design/human-interface-guidelines/scroll-views)、[UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)、[UIScrollEdgeEffect](https://developer.apple.com/documentation/uikit/uiscrolledgeeffect)、[UIScrollEdgeEffect.Style](https://developer.apple.com/documentation/uikit/uiscrolledgeeffect/style-swift.class)（內容讀自 DocC JSON）
- Web：[MDN backdrop-filter](https://developer.mozilla.org/en-US/docs/Web/CSS/backdrop-filter)、[MDN blur()](https://developer.mozilla.org/en-US/docs/Web/CSS/filter-function/blur)
