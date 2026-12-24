---
status: accepted
supersedes: 0003-brand-tint-for-root-tab-selection.md
---

# 選取指示一律是「中性底 + tint 前景」,導覽 chrome 每個控制項各自成膠囊

取代 [ADR-0003](0003-brand-tint-for-root-tab-selection.md)。

> **2026-09-09，#303／#304 更新**：中性表面、tint 前景與媒體背景語意仍有效。
> 共用材質改採 liquid_glass_widgets 1.4.1 公開預設，撤銷第 5 節及其後續實作中
> 只為舊 shader 邊緣強度而調整 Fresnel、光照、色散、折射率與 blur 的要求。
> 以下量測與更正史保留供追溯，不是新版的校準目標。一般模式不另畫邊線，提高
> 對比才補明確邊界；提高對比與降低透明度各自使用不透明、無 shader 降級。
> 第 3 節的 root tab 70% 膠囊與自畫選取層已由 #305 移除；套件接手選取繪製與指標互動。
> 日期選擇器已由 #306 改用 `GlassSegmentedControl.scrollable`，移除自畫膠囊及手算欄寬／中心。
> 下方 #169 的自畫選取填色理由僅保留歷史脈絡，不再是目前實作要求。

> **2026-12-22，#1885 修訂第 4 節**（trip-planner#1879 iOS 27 外框）：返回 chevron 自成一顆玻璃，
> 標題不再包在玻璃膠囊裡；主分頁改用大標題，行程頁以 hero 當頁面標題（anchored）。
> 第 4 節原本「返回與標題共用一顆膠囊」的分組已被取代，原文保留於該節「舊決定」供追溯。
> 選取指示的中性底＋tint 前景（第 1～3 節）不受影響。

> **2026-12-22，第 1 節修訂（trip-planner#1879 owner 決定）**：日期選擇器（行程頁與地圖的 Day 列，
> `TpHorizontalSelector`）的選中底改為淡柔褐，對齊原型 A2-map 與 Web：一般 `primaryContainer`；
> 提高對比／降低透明度改為疊在軌道上的不透明色；地圖媒體背景上為深色 `tintBackground` 疊
> `secondary` 的不透明色。前景仍是柔褐，選中文字對底 ≥4.5。root tab bar 與其他選取指示仍是
> 中性底＋tint 前景；登記為 `CODING_STANDARDS.md`「取色」例外 ④。

> **2026-12-22，第 1 節再修訂（trip-planner#1879 owner 決定，root tab 那半）**：root tab bar 的選中膠囊
> 也改為淡柔褐，對齊原型與 Web：一般、提高對比與降低透明度都是 `primaryContainer` 疊 `surface` 的不透明色
> （深色玻璃上半透明的淡柔褐只有 4.4:1，不透明才讓選中標籤 ≥4.5）；地圖媒體背景上為深色 `tintBackground`
> 疊 `secondary` 的不透明色。字符與標籤仍是柔褐，選中不只靠底色。實心柔褐仍不得鋪成選取膠囊的底；
> 其他選取指示（chip 以外）維持中性底＋tint 前景。同列於 `CODING_STANDARDS.md`「取色」例外 ④。

> **2026-12-22，#716 再修訂第 4 節與媒體可讀性**（owner 實機看過 0.51.0 後決定）：主分頁不再有大標題；
> 右上統一為「＋、…或篩選」一顆膠囊加獨立帳號鈕，不再有實心柔褐主要動作；分帳與地圖的行程下拉恢復成
> 靠左的玻璃膠囊。地圖上承載文字的膠囊改用日期選擇器的 70% 中性底，見「行程下拉與景點膠囊可讀性更正」。

## 為什麼推翻 ADR-0003

ADR-0003 主張 root tab bar 的選取膠囊該用品牌柔褐鋪底、字符反白,論據是:

> iOS 26「電話」app 的 tab bar 選取態是強調色實心底 + 反白字符 + 強調色標籤
> —— Apple 自己就拿強調色當選取背景。

**這個論據經像素實測為錯誤。** 對 iOS 26「電話」app 通話記錄分頁的截圖做水平掃描
(y = 圖示列中央):

| x | 值 | 是什麼 |
|---|---|---|
| 60–236 | `#16`–`#28` | tab bar 容器(值持續變動 = 內容從玻璃透出) |
| 308 | **`#363636`** | 選取膠囊起點 —— 中性灰,比容器亮約 20 階 |
| 378 | **`#4D8DE3`** | 時鐘字符 —— 系統藍 |

標籤同樣是系統藍(`#5EACF7`)。**強調色在前景,不在背景**,與 ADR-0003 的描述正好相反。

ADR-0003 當時是為了推翻 #118 而寫,理由是「#118 把『Apple 不這樣做』當成事實」。
實際上 #118 的方向是對的,它缺的只是證據;ADR-0003 則用了一個同樣未經驗證的反向斷言
去推翻它。**兩份文件犯的是同一個錯:用沒量過的斷言當前提。**

ADR-0003 關於「HIG 沒有規定選取指示的形狀或配色」的觀察仍然成立,那部分不受影響 ——
本 ADR 選中性底不是因為 HIG 規定,而是因為那是 Apple 實際的做法,而本專案的目標是
對齊 iOS 26 的觀感。

## 決定

### 1. 選取指示:中性底 + tint 前景

適用於所有選取指示（日期選擇器與 root tab bar 除外，見文首兩則 2026-12-22 修訂）。膠囊本身走中性語意層,品牌柔褐上在字符與標籤。

`GLOSSARY.md` 的「tint 只用於前景」因此**回到沒有例外**的狀態。

順帶修掉兩個實測發現的問題:

- 選取字符先前是 `onPrimary`(純黑 `#000000`)坐在柔褐膠囊上 —— 低對比且顯髒。
- 選取標籤先前是 `primary`,與它所坐的膠囊底**同一個色相**。

### 2. 未選取的字符與標籤同色

實測我們的未選 icon 是 `#919197`(中灰)、label 是 `#F9F9FB`(近白)—— 同一顆 tab
裡兩者不一致。Apple 兩者都是近白(`#F7F7F8` / `#F6F6F6`)。統一為近白;未選態靠
「沒有膠囊」與「不是 tint」區分,不靠變淡。

### 3. root tab 選取指示交由套件繪製（#305 取代舊比例決策）

2026-09-09，母規格 #303 已同意採 Liquid Glass 1.4.1 的預設幾何與互動。
root tab 移除 70% 自畫膠囊、activeIcon 疊層、負 indicatorExpansion、tabPadding
對齊補償及模擬套件文字高度的 TextPainter。選取填色使用公開 indicatorColor
指定中性語意色，字符與標籤保留品牌 tint；媒體背景與無障礙降級沿用共用配方。

仍保留兩項薄整合：

- 套件 1.4.1 的 TabBarBottomLayout 對 BottomBarTabItem 傳入 `onTap: null`，
  使內容的鍵盤啟用沒有回呼。App 提供指標可穿透的鍵盤／讀屏區域，排除套件重複
  focus／semantics；真正的觸控與拖曳仍由套件處理。branch 換頁後恢復目前 tab 焦點。
- 套件固定 barHeight 會讓 300% 文字再次縮小；App 明確指定 label typography，
  只依這份 App 自有字級與間距增加公開 barHeight，並同步 shell、內容與 accessory
  佔位。不讀取或反推套件內部文字、選取膠囊與裁切幾何。

測試改驗實際選取填色與移動、文字邊界、44pt 觸控區、selected semantics、點選、
拖曳、讀屏、Tab／Shift-Tab、Enter／Space 及分支狀態；不再把舊比例當作契約。
以下保留 0.x 時期的量測與選擇，作為歷史脈絡：

#### 舊決定（已被 #305 取代）

`GlassTabBar` 的 `indicatorExpansion` 預設 `horizontal: 12`,我們未曾覆寫,結果膠囊
比自己的欄位還寬(實測欄寬 275px、膠囊 341px = **124%**),溢出到左右鄰居。
Apple 約 70%。

### 4. 導覽 chrome：動作一顆膠囊、帳號一顆、行程下拉一顆（#716 修訂）

2026-12-22，owner 用 0.51.0 實機看過後修訂 #1885 的分組：

- **右上固定兩顆玻璃**：「新增」與「…」（或篩選）收在同一顆 `TpToolbarActionGroup`，左新增、右選單；帳號獨立
  一顆在最右。行程一覽、分帳、收藏三頁同一格式，窄螢幕與最大字級也不折疊。實心柔褐主要動作移除。
- **主分頁沒有可見標題**：移除 `large` 模式與捲動後的 inline 標題；`TpRootHeaderConfig.pageName` 只給讀屏。
- **行程下拉是玻璃膠囊**：分帳與地圖用 `TpRootTitleMode.capsule`（沿用 #1885 之前的
  `TpNavigationGlassTitleSurface`），靠左、捲動時一直在、長名稱截斷。
- 返回自成一顆玻璃、行程頁的 `anchored` 與 `inline` 標題不包膠囊，沿用下方 #1885 的決定。

取捨：主分頁少了標題文字，目前位置改由 tab bar 的選取態承擔；換到的是內容往上補滿，以及三頁一致的按鈕位置。

#### #1885 的決定（大標題與實心主要動作已被 #716 取代）

2026-12-22，#1885 依 trip-planner#1879 的 iOS 27 外框原型修訂本節的分組：

- **返回自成一顆玻璃**：`config.leading` 是獨立的 44pt 玻璃圓鈕（`TpToolbarIconButton`，不再傳
  `plain: true`），不再與標題共用膠囊。
- **標題不在膠囊裡**：inline 標題直接畫在頂部帶狀遮蔽上（`tp-root-header-title`），root header
  不再有 `TpGlassSurface` 標題膠囊。釘住的標題與捲上來的內容之間，改由帶狀遮蔽（`ProgressiveBlur`
  ＋不透明區）隔開，不再靠膠囊。
- **標題模式**（`TpRootHeaderConfig.titleMode`）：
  - `large`：主分頁（行程一覽、分帳、收藏、Bot）在內容最上方放 34pt 大標題，捲到標題列底下後
    標題列才淡入置中 inline 標題。
  - `anchored`：頁面自己的標題區塊（行程頁的品牌 hero）包在 `TpRootTitleAnchor` 裡，捲到標題列
    底下後才出現 inline 標題；hero 在畫面上時標題列不重複頁面標題。內容太短、hero 捲不到標題列
    底下時，標題列也不顯示 inline 標題（不做 fallback），行程頁的「切換行程」入口改放在 hero
    行程名稱旁的 chevron 鈕，所以不需要等 hero 捲走（owner 決定，2026-12-22）。
  - `inline`：標題一直顯示（地圖、空／載入狀態、行程頁編輯順序）。
- 動作與帳號維持各自一顆玻璃圓鈕；實心柔褐的主要動作（`TpToolbarPrimaryIconButton`）排在最右。

依據：iOS 27 系統 app 的返回 chevron 是獨立玻璃鈕、標題是 bar 上的純文字，大標題頁捲動後才縮成
inline（HIG Toolbars／Navigation bars；研究文件見 trip-planner `docs/research/2026-12-21-ios-liquid-glass-buttons-sheets-accent-color.md`）。

#### 舊決定（已被 #1885 取代）

Header 從「一顆 64pt 玻璃膠囊包住標題 + 切換 + `⋯` + 頭像」改成**每個控制項各包一顆**
—— 返回、標題(含 chevron)、`⋯`、頭像各自獨立,中間的空隙直接透出內容。

依據是 iOS 26「訊息」app:`‹ 121`、頭像、`roybee903@icl… ›`、視訊鈕四個各自成膠囊。
標題**保留**且包在自己的膠囊裡 —— 這同時解決了「釘住的純文字標題會與捲上來的內容
重疊」的問題,不需要拿掉標題。

控制項全部釘住,內容從膠囊下方與空隙之間捲過。

> **本項的分組粒度已更正,以下是更正後的版本。** 原文寫成「返回、標題(含 chevron)、
> `⋯`、頭像各自獨立」四顆膠囊,實作是**三顆:返回鍵與標題共用一顆,動作與頭像
> 各自一顆**。

`lib/ui/tp_root_scaffold.dart:143`–`193` 把 `config.leading` 與標題包進同一個
`TpGlassSurface`,程式碼註解就寫在 `lib/ui/tp_root_scaffold.dart:136`:「返回鍵與標題是
**同一組**,包在同一顆膠囊裡」。右側的 `TpHeaderActionRow`
(`lib/ui/tp_root_scaffold.dart:195`)只是帶間距的 `Row`,動作與
`TpAccountAvatarButton`(`lib/ui/tp_root_scaffold.dart:214`)各自是一顆玻璃圓鈕。

依據仍是同一張 iOS 26「訊息」app 參考,只是讀法修正了:`‹ 121` 是**一組** —— 返回字符
與它所屬的內容同屬一顆膠囊,不是兩顆各自浮著。原文把那一組數成了兩顆。本項的決定
(「不是一整片玻璃板、每組各自成膠囊」)不變,變的只是「一組」的邊界在哪。

這個粒度與 `GLOSSARY.md`「動作群組」的定義相符:相關的 bar button 共用一片玻璃容器,
不相關的(帳號)另起一顆 —— 返回與標題相關,頭像不相關。

### 5. 玻璃邊緣做回來,強度用 Apple 的量級

> **本項已於 #169 更正兩次,以下是更正後的版本。** 原文的「材質完全不產生邊緣」是
> **模擬器**的結論,真機不成立;更正紀錄見本節末尾的「更正史」。

實測「邊緣峰值高出內部填色」的差值:

| | 邊緣高出填色 | 量在哪 | 沿邊緣是否均勻 |
|---|---|---|---|
| iOS 26 訊息 標題膠囊 | **+28 ~ +33** | 真機截圖 | 是(x 360→810 全程一致) |
| iOS 26 電話 編輯膠囊 | **+29** | 真機截圖 | 是 |
| Tripline 標題膠囊 / 頭像圓鈕(v0.13.0) | **+125 ~ +138** | **真機** | 是 |
| Tripline DAY tab 軌(v0.13.0) | **+20 ~ +31** | **真機** | 是 |
| Tripline 標題膠囊(同一版) | **0** | **模擬器** | —(量不到邊緣) |

同一個 build,模擬器量到 0、真機量到 +125。差距全部來自材質:**模擬器不渲染
LiquidGlass 的材質邊緣光**。

修法分成兩層,對應兩個獨立的來源:

1. **畫上去的細邊**(`TpGlassEdge`,`onSurface` @ 12%)。這一層模擬器與真機一致 ——
   DAY tab 軌只有這一層,真機量到 +20~+31,恰好落在 Apple 的量級。保留。
   顏色由 `onSurface` 低透明度導出,讓兩種明暗模式各自得到可見的邊界(深色是偏亮的
   細邊、淺色是偏暗的細邊),而不是寫死白色 —— 淺色模式的填色本來就接近白,再加
   白邊等於沒有。
2. **材質自身的邊緣光**。真機上這一層就是 +125 的來源。#169 依 30/125 的比例調降
   `ambientRim`／`glowIntensity`,**但該調整值未經真機確認**。

   而且 #169 讀套件原始碼(0.22.1)發現:在 `GlassQuality.standard` 下,
   `shaders/lightweight_glass.frag` **沒有 `ambientRim` 這個 uniform**,
   `uGlowIntensity` 取的也是 `LightweightLiquidGlass` 的 widget 欄位而非
   `settings.glowIntensity`;該 shader 的邊緣來自硬寫死的 `kRimAlphaBase = 0.65`、
   `kMinRimVisibility = 0.35` 與 `uLightIntensity`／`uRefractiveIndex`／`uThickness`。
   **所以那組調降在目前的算圖路徑上預期是無效的**,要真的壓到 +30 得改走 premium
   路徑或升級套件 —— 尚未決定,詳見 #169。

#### 更正史

- **初稿**:寫「我們是 Apple 的 4 倍,要調弱」,依據是使用者提供的 +119 截圖。那張圖
  出自 `ab5fb19`(「玻璃邊緣交還材質,移除四處畫上去的描邊」)之前的 build,量到的是
  一個早已被移除的描邊。
- **第一次更正**:改寫成「材質並沒有接手,差值恆為 0,所以把邊緣做回來」。那組 0 是
  **模擬器**量的,真機是 +125 —— 方向對(邊緣要畫回來),但「材質不產生邊緣」這個
  理由是錯的。
- **第二次更正(#169,本次)**:材質確實會產生邊緣,而且過強;畫上去的細邊則剛好落在
  Apple 的量級。兩層分開處理。

## Consequences

- ADR-0003 標記為 superseded,原文保留供追溯。
- `GLOSSARY.md` 的 tint 詞條回到「一律前景、沒有例外」。
- **無障礙 fallback 不變**:提高對比／降低透明度時仍收斂為中性不透明,本來就是中性,
  這次改動反而讓一般模式與 fallback 的語意一致了。
- Header 拆成多顆膠囊會動到 6 個 root 畫面與路由畫面的版面,是這批改動裡最大的一塊。
- 2026-12-22 #1885：返回改獨立玻璃、標題拿掉膠囊並加入大標題／anchored 模式後，原本「標題膠囊
  隔開捲上來的內容」改由頂部帶狀遮蔽承擔；下方各遷移節與量測中提到的「標題膠囊」是當時的元件，
  不再存在於 root header。
- 日期選擇器的軌**已於 #169 改回玻璃**,與其餘 chrome 用同一組材質參數(原文寫「不受
  影響:它在 v0.12.0 已改成 `BackdropFilter` + 填色」—— 那次換掉的理由同樣是模擬器
  的假象)。選取膠囊維持自畫的中性填色,巢狀在玻璃層裡的子玻璃顏色會被母層吃掉。

### 日期選擇器遷移（2026-09-09，#306）

新版公開控制項已自行提供軌道與選取底，不再外包 `TpGlassSurface`，也不再維護
`_optionWidth`、捲動中心與自畫 ShapeDecoration。選取底透過 `indicatorColor`
指定中性語意色；水平滑動只瀏覽，`selectionAlignment: center` 交由套件置中。

仍保留的薄整合與理由：

- 公開 `GlassSegment.icon` 可接受 widget，但沒有任意 label builder 或 App key 欄位。
  以此插槽承載水平標籤、圖示／資料圓點及既有操作 key，內容採自然寬度；完整讀屏
  標籤仍交 `semanticLabel`。不在 App 重建 gesture 或定位 overlay。
- `preferredHeight` 只量測 App 自有文字行高、44pt 下限及公開 control padding，
  同步時間軸固定列與地圖內容避讓，不反推套件內部幾何。
- 外接鍵盤左右鍵沿用 App Focus；被動 pointer listener 只取得焦點，
  切換選項與拖曳仍由套件處理。套件不回呼同一 index，故目前選項的內容補
  一個 tap recognizer；它不處理 drag，不疊 overlay，保留時間軸點目前 Day 回到
  當日開頭。Enter／Space 也可重新啟用目前範圍。
- 讀屏普通點按仍採套件預設，提供「重新選取目前範圍」具名 action 保留再次
  選取的功能。App 不重複宣告 selected，讓 custom action 合併到套件原 label
  節點；重複 selected flag 或兩個 tap handler 會分裂成空白按鈕，測試禁止此情形。
- 套件 1.4.1 即使在 `GlassAccessibilityScope(reduceMotion: true)` 下仍會以
  300ms 捲動置中。公開行為測試已重現；只在公開 ScrollController 的 `animateTo`
  轉為 `jumpTo`，不改套件計算的目標與選取延遲。

十態矩陣以實際像素確認選取底會移動、未選取軌道可區分，以及提高對比／降低
透明度各自不透出背景；這是本機內容與幾何證據，不代表真機折射材質已驗收。

### 導覽外框與帶狀遮蔽遷移（2026-09-09，#307）

`GlassAppBar` 接手固定 bar 的自然寬度與標題置中避讓；移除 `TpToolbarSlots`、
`TextPainter` 寬度反推、群組固定 slot 與 sheet 左右等寬佔位。相關動作以
`GlassButtonGroup(showDividers: false)` 共用一片玻璃，子 `GlassButton` 採透明樣式，
同時接手 pointer、Tab／Enter 和讀屏；不再使用僅支援 pointer 的群組 GestureDetector。
bar button 不再覆寫舊版 interactionScale／stretch。

上下帶改用公開預設 `ProgressiveBlur` 與 soft `GlassScrollEdgeEffect`，移除六層
BackdropFilter、每層 sigma、peak／edge alpha、55% 區段比例與手製兩段漸層。
ProgressiveBlur 在 1.4.1 自行 ClipRect；App 保留 IgnorePointer 與內容／控制項層級。
公開元件不處理 App 的 Reduce Transparency，也沒有同時滿足固定不透明區及
獨立羽化的設定；因此提高對比與降低透明度各自保留 ColoredBox 不透明區，羽化
交給套件 soft effect。媒體背景的 35% 語意暗化透過公開 fadeColor 保留。

浮動 header 的返回與任意標題 widget 共用膠囊、帳號另組及 safe area 屬產品組裝，
繼續以 Row 和共用 TpGlassSurface 承接；它沒有 slot 反推或材質重寫。TpHeaderTitle
保留 inline 文字語意與省略規則；route 與 sheet 的 close guard 均保持在 App 層。

像素測試比較獨立公開套件參考組裝，原 renderer 亮度 197、新預設約 162，先失敗
再替換通過；另保留內容可讀性、控制項清晰、觸控穿透與不透明降級。headless 的
ProgressiveBlur 使用 uniform fallback，以上不是 Impeller 真實 shader 或真機材質驗收。

### 選單遷移（2026-09-09，#308）

`GlassMenu` 接手面板、`OverlayPortal`、開關 morph 與螢幕邊界調整。移除
`RawMenuAnchor`、自畫玻璃面板／動畫、上下翻轉估算、最長標籤面板寬度反推，
以及舊 shader 專用的 menu settings。入口前景維持品牌 tint，面板採共用新版
預設與獨立不透明降級。

精確 1.4.1 的普通非捲動 `GlassMenuItem` clone 會忽略讀屏 tap 回呼，已用公開
語意操作重現「預期 1 次、實際 0 次」。因此保留公開自訂內容
`GlassMenuLabel(child: GlassMenuItem(...))`：套件仍畫項目與焦點／按壓回饋，
App 只轉接 selected、停用原因、語意 tap、初始焦點和 Esc。此路徑不使用套件
滑動選取膠囊，採項目自身的 hover／focus／press 呈現，不重建材質或選取動畫。

自訂內容的公開高度需明確提供，故保留文字量測來容納換行與放大字級；量測
只決定項目內容高度，不再計算面板位置，亦不設定固定 `menuHeight`。寬度由
公開 `menuWidth` 約束為可用螢幕內最多 280pt；`autoAdjustToScreen` 與
`menuPadding` 接手邊界和 safe area。降低動態效果時，除套件 morph 政策外，
公開設定另停用面板 interactionScale／stretch 與項目 press scale。

`TpMoreMenuController` 只把按鈕與卡片長按統一交給公開 `GlassMenuController`，
並在每次 open 重置單次選取去重。選取同步啟動關閉與業務回呼，不等待動畫，
原有破壞性確認流程不變。探索頁與新增停留點的地區選單亦共用此入口，保留
目前選取語意、地區切換與原搜尋查詢。

精確 1.4.1 的 route listener 在 GoRouter declarative 導航更新期間呼叫
`OverlayPortal.hide`，會觸發 persistentCallbacks 斷言；既有 JSON 匯入導航測試
可重現。公開 controller 沒有立即 dismiss 或停用 route listener 的選項，故 App
以 root `OverlayEntry` 提供無 ModalRoute 的套件 host，透過公開
`CompositedTransformTarget`／`Follower` 連結原觸發點。App 不手算 popup 位置、
不重畫面板：普通關閉等待套件 morph 完成，原頁或祖先 route 切換及 dispose
才移除 host。host 捕捉原頁 theme／MediaQuery，媒體與玻璃設定讀原 scope；
依賴或業務項目／入口狀態變更先關閉，下次開啟重新捕捉，避免舊字級、
可及性設定或停用原因殘留。

Bold Text 的實際字重同時套用於量測及呈現。以真實 regular／bold 字型的
公開文字省略與勾號矩形測試驗證，避免 Ahem 相同字寬造成假綠。

### Sheet 遷移（2026-09-09，#309）

移除 `_appLargeSheetSettings` 的舊 shader 校準與 halfSettings 重複覆寫；
一般態讓 `GlassModalSheetScaffold` 自行解析套件 sheet 預設。
移除 93%／62% 高度、28／0 圓角與零 margin，保留 fixed `{large}`／
resizable `{medium, large}`。原先 0.85 fillThreshold 與 gradual 本來就是
這個公開 scaffold 的預設，刪去是消除重複設定，不宣稱因此改變畫面；
不可混用 `GlassModalSheet.show` 的另一組預設。

large 的不透明內容色保留系統 surface；提高對比或降低透明度則各自提供
不透明設定與 minimal 品質，不能只靠 blur 歸零。regular Account 保留
560×720 置中 form-sheet 幾何，以公開 `GlassContainer` 接手材質與圓角，
取捨見 ADR-0010。沒有 App 自製的捲動交接控制器可刪，套件公開 controller
與原有可捲動內容已能完成同一手勢的展開／捲動交接。

App 保留 route、dirty／submitting／關閉去重、內層 Navigator、拒絕後復位、
child identity 與鍵盤收合。公開 `show` 入口不能取代這些非同步關閉保護；
薄 route 另尊重 Reduce Motion，進出不位移。共用鍵盤 listener 只做 unfocus，
不是舊版 sheet 手勢 workaround。

測試以公開參考組裝比較 medium 材質與左上圓角、regular 材質與幾何，並驗證
獨立不透明降級、真實拖曳、長清單及未儲存保護。這些 headless 像素與操作證據
不是 Impeller shader、PlatformView 或 iOS／Android 真機材質驗收。

### 媒體日期與帳號可讀性更正（2026-09-10）

1.4.1 的 scrollable 日期軌道不會因 glass settings 改變底色；原本未選日期
使用半透明 `onSurfaceVariant`，帳號亦未承接媒體合成設定。深色模式的亮色
地圖背景上，真 App 元件與實際字型的日期對比僅 1.105:1，不能用 token
名目色或「已指定媒體 recipe」作為可讀性證據。

使用者比較全不透明方案與半透明方案後，選擇後者：僅媒體上的日期軌道與
帳號採 70% `surfaceContainerLow`，未選日期及帳號符號採不透明 `onSurface`。
保留圖磚透出的取捨由此處明文限定；共用 35% 媒體暗化值、標題、底部 tab、
POI 及地圖圖資不變，選取日期仍採中性底與品牌 tint 前景。這是前景與底色
配對的產品例外，不恢復任何舊 shader 校準。提高對比與降低透明度仍各自
收斂為不透明系統底；非媒體外觀不變。

新增回歸以真 `TpHorizontalSelector`／`TpAccountAvatarButton`、Roboto 與
Cupertino 字型驗證 Light／Dark、亮暗背景的合成像素、獨立不透明降級及
44pt／日期點選捲動／帳號導航。此證據限於 App 自有色彩與操作，不能代替
原生 PlatformView、Impeller 或真機 Liquid Glass 材質驗收。

### 帳號與定位透明度更正（2026-09-10，後續使用者確認）

使用者再次比較地圖畫面後，確認帳號與定位背景需更通透、接近標題玻璃，
但圖示仍須清楚，日期列不變。本節只取代上節帳號的 70% 中性底策略；
日期 70% 底色、未選文字 4.5:1、200% 字級與選取 tint 契約繼續有效。

帳號與定位改用同一個共用圖示配方：45% 黑色填色與白色媒體前景，
透過套件公開 glassColor／platformViewFallbackColor 設定；其他媒體控制項
仍採 35% 暗化。定位移除原本不透明 Material 背景，接上公開 GlassButton，
保留 44pt、原圓角方形、定位中進度與禁重入、首次點擊請求權限。
提高對比或降低透明度任一啟用時，兩顆皆改不透明系統底與對應前景。
定位中改由同配方的 TpGlassSurface 呈現進度，保留 disabled 按鈕語意且
沒有回呼；避免套件 disabled 對整顆按鈕降為 50% opacity，破壞不透明降級。

真元件黑白背景像素差的 baseline：帳號 29.8%、定位 0%；修正後皆為
54.9%，圖示對比至少 3:1。測試另覆蓋真 TripMapScreen 的組裝，底圖由
mapBuilder 取代；這是 App 自有填色、幾何與操作證據，不是原生圖磚、
Impeller 或真機 Liquid Glass 光學驗收。前述更正史與各次證據保持原歸屬。

### 行程下拉與景點膠囊可讀性更正（2026-12-22，#716）

圖磚恆為亮色，35% 暗化的膠囊合成後約是中灰：owner 實機回報行程名稱與底部景點看不清楚。以真 `TripMapScreen`
疊在白色圖磚上，量文字對實際合成底色的對比（`test/ui/tp_map_controls_legibility_test.dart`）：

| 文字（白色圖磚） | 修正前 | 修正後 |
|---|---|---|
| 行程下拉 | 3.50 | 7.68 |
| 目前景點主標 | 1.08（柔褐） | 6.27（白） |
| 景點副標 | 1.84（白 65%） | 5.08（白 85%） |
| 目前景點序號 | 7.58 | 7.58 |
| 其他景點主標 | 2.43 | 6.27 |
| 其他景點序號（day 1） | 1.10（日別色） | 5.61（白） |

決定：承載文字的媒體膠囊與日期選擇器共用同一份 70% `secondary` 底（`tpMediaTextGlassSettings`），保留圖磚透出；
文字一律白色。柔褐在 70% 底上只有約 3:1，要留柔褐就得把底加到約 83% 以上，會和同頁的 Day 列不一致，所以目前卡
改以粗體與實心徽章表達，取代 #1889 的柔褐標題。帳號、定位（45% 黑）與底部 tab（35% 暗化）不變。提高對比與降低
透明度仍各自收斂為不透明系統底。這是 App 自有填色的合成像素證據，不代表原生圖磚或真機玻璃的光學驗收。

### 邊緣光與選單材質更正（2026-09-11，#319）

2026-09-09 的「一般態不另畫邊線、材質沿用 1.4.1 公開預設」仍然成立，但本次以
本 build（`a5e44f9`／0.26.6+37）的 iPhone 14 Pro／iOS 16.6 真機錄影，用第 5 節
同一套「邊緣峰值 − 內部填色」量法比對使用者提供的 Apple Music 參考圖後，確認
兩項差異來自套件材質本身，改動只用公開參數：

| 表面（深色、premium） | 本次真機 | Apple Music 參考 |
|---|---|---|
| bar button／標題膠囊 四邊 | +73 ～ +78，四邊均一 | 返回圓鈕：頂 +50、底 +50、左右 0 |
| root tab bar 左／上／下 | +112／+112／+102 | 迷你播放器：頂 +66、側邊 0 |
| 選單面板 四邊 | +40 ～ +61 | 頂 +63、側邊 0 |
| 選單面板內最低亮度 | 1 ～ 18（後方黑帶、白標題穿透） | 41 ～ 42（看不出字形） |

淺色白底上 bar button 四邊只有 +3～+4，沒有白框；plain「⋯」一般態確認無框。

- 全周亮環是 Premium 路徑的 Fresnel 項，與光照方向無關；`fresnelStrength`
  由 1.0 改 0.5（`tpNavigationFresnelStrength`），預期讓環落回參考的
  +30～+60 量級，頂緣方向性高光仍由 `lightIntensity` 提供。沒有選 0：套件
  文件說 0 對應 Messages 按鈕，但第 5 節曾量到 Messages 標題膠囊側邊
  +28～+33，不是 0。
- 選單面板改走 regular 類配方 `tpMenuGlassSettings`：白色 veil（淺 72%／深
  18%）加 blur 24，預期面板最低亮度接近參考、字形不再穿透；提高對比／降低
  透明度改 `surfaceContainerHigh` 不透明底，因真機提高對比時黑面板落在黑頁面
  （0 對 0）沒有邊界。導覽 clear 類配方不變。

上表是修正前的量測；兩個新數值只是由此推導的預期目標，尚無修正後真機證據，
下一輪真機要重新量四邊峰值與面板最低亮度才算驗收。iOS 16.6 走 Impeller
premium，中途曾因 thermalDegradation 降到 standard 十餘秒，這段畫面不當作
premium 證據；standard 期間唯一的一般態情境（chat-draft-after-account-close，
PTS 58.6–58.8）composer 邊緣 246–248、沒有描邊。緊接的 PTS 58.9 起黑色實線
＋全白底是測試 wrapper 注入 Increase Contrast 後的 minimal 降級（`tpGlassEdgeColor`
72% 黑），不是 standard renderer 的問題，`glowIntensity` 不動。

### 邊緣光第二次更正：光照強度與深色 rim 暗化（2026-09-11，#319 收尾）

上一節的兩個預期值以 0.26.7（`30f0506`）同裝置、同量法重驗（run 34582660390）：
選單面板最低亮度 38～45、字形不可辨識，提高對比邊界 44 對 0 —— 成立。
但 `fresnelStrength` 0.5 只讓 bar button／標題膠囊由 +73～+78 降到 +57～+65，
root tab bar 幾乎沒變（+95～+110）。讀套件公開 shader 後確認上一節的歸因是錯的：

- premium（`liquid_glass_final_render.frag`）的環主要是 `directional = (main + opposite×0.8)^1.5 × lightIntensity × 3`，
  反向 lobe 0.8 寫死，所以四邊都亮；Fresnel 只佔 `0.12 × fresnelStrength`，減半只拿掉 0.06。
- 兩條路徑不是 thermal 決定的：`GlassTabBar.bottom` fallback premium，`GlassContainer`／`GlassButton`／
  `GlassSegmentedControl`／`GlassMenu` fallback standard，而 App 沒有提供 premium scope。同一畫面在
  standard 窗與 premium 窗各量一次：tab bar +61 對 +110，header 圓鈕與標題膠囊兩窗都是 +57～+65 ——
  浮動 header 從未進 premium，其環由 `lightweight_glass.frag` 寫死的 `kRimAlphaBase 0.65`／
  `kMinRimVisibility 0.35` 主導，`lightIntensity` 幾乎無感。

決定（仍只用公開參數，共用設定函式內）：

1. `lightIntensity` 取 theme 預設的 0.35 倍（`tpNavigationLightIntensityScale`）。以實測反推公式常數後，
   root tab bar 頂／左預期 +110 → 約 +61、右／下 +92 → 約 +50；側邊 0 做不到。
2. 深色 `edgeAbsorption` 0.3（`tpNavigationDarkEdgeAbsorption`）。它是 lightweight 路徑末端唯一公開的
   rim 壓低項（`rim × (1 − a × dirScale)`，對側 dirScale 1.28 > 主光側 0.72，所以壓出方向性），
   header 預期頂／左 +57 → 約 +42、右／下 → 約 +30；premium 亦在高光 mix 前乘在體色，tab bar 再降到
   約 +58／+44。0.3 是套件文件「明顯 rim 暗化」值，也是對照 HIG 參考選的產品取值，不是 Apple 固定數值；
   0.12 推估只降 −6～−11。淺色維持 0：premium 在白底套 0.3 推估 −40／−78，等於刻出暗框。

沒選的方案：把 header 改 premium（同裝置已 thermalDegradation 兩次）、`refractiveIndex` 低於 1（直接乘在
standard rim alpha，但會改折射語意）、各 feature 自帶參數（違反共用設定函式規則）。媒體 frosted 路徑不讀
`edgeAbsorption`，無障礙降級仍歸零。兩個新值在當時（2026-09-11 決定時）仍是公式推估，待 0.26.8
真機重量測四邊峰值才算驗收。證據與推估腳本在 #319 evidence 的 `specular-final/`。

同日稍後 0.26.8（`816ef76`，run 34591742975）同裝置、同量法重量測：header 圓鈕 +47／+33／+43／+32、
標題膠囊 +45／+43／+30、root tab bar +71／+68／+52。header 落在推估範圍；tab bar 高於推估的
+58／+44，但最亮側已到參考頂緣 +66 量級，全周環轉為方向性、無黑框。側邊殘環是套件雙向 lobe
寫死的公開能力極限，已接受，不再加光照修正。淺色白底 +1～+4 無新增暗框。此段只量邊緣高光；
同 run 發現媒體上的淺色標題文字漏套媒體前景（2.6:1），至少 0.26.6 已存在的既有契約缺陷，由 #319 的
0.26.9 修正，紀錄在 [1.4.1 遷移紀錄](../liquid-glass-1.4.1-migration.md)。

### 深色選單底色依使用者參考圖更正（2026-09-15）

使用者要求圖 1 的行程操作選單參考圖 2 的樣式；圖 2 可見的 root tab bar 採
較深且通透的玻璃。此次以 root tab bar 為材質基準，深色選單改共用導覽底色
（目前白色 8%），取代 #319 的 18% 白膜，減少整片偏灰白的外觀。
文字背景仍保留 blur 24；淺色白色 72%、快捷動作與分組、圓角、共用邊緣光、
提高對比及降低透明度的獨立不透明容器降級維持原契約。

此段只取代前述深色選單底色決策。#319 的量測屬於舊配方，不能轉作新配方的
驗收結果；新版須另取實體 iOS 裝置畫面核對材質與背景文字干擾。

### 地圖上的控制項跟著 App 深淺（2026-12-24，#767）

取代上面「媒體日期與帳號可讀性更正」「帳號與定位透明度更正」「行程下拉與景點膠囊
可讀性更正」的深底白字與 35%／45%／70% 三種暗化。地圖圖磚固定淺色，圖磚上的控制項
與其他頁面共用同一份玻璃：底色是卡片色系（淺色 90%、深色 93%），前景是 `onSurface`。
底色夠不透明，白、黑圖磚上文字與圖示都 ≥4.5:1，由
`test/ui/tp_map_controls_legibility_test.dart` 與
`test/ui/tp_map_icon_transparency_test.dart` 守門。選取底是不透明的 `primaryContainer`。
提高對比／降低透明度改用不透明的 `surfaceContainerLow`。選單同色系、96% 不透明。
真機材質觀感尚未驗收。

## 方法論備註

### 2026-09-09 全範圍盤點（#310）

composer、POI accessory 與地圖上的既有玻璃控制已承接 #304 的共用預設材質，不再保留
局部 blur／光學校準。正常模式保留媒體 scope、35% 產品暗化值與白色前景，因圖磚維持
日間樣式而套件不替 App 判定原生圖磚亮度；它們透過公開色彩設定與
`platformViewBackdrop` 共存路徑提供，不代表原生地圖能被 shader 折射。
提高對比或降低透明度時，不透明表面已遮住媒體，bar 前景改為 `onSurface`；
不將正常模式的白色沿用到淺色不透明表面。品牌選取前景仍維持既有 tint。
POI 內容卡保持非玻璃，動態高度、分頁／marker 同步、composer 草稿及鍵盤配置
仍屬產品契約。完整移除／保留清單、切片 commit 與驗證限制見
[1.4.1 遷移紀錄](../liquid-glass-1.4.1-migration.md)。裝置材質／效能驗收仍未完成。

本 ADR 早期的外觀比較數字來自像素量測,而不是目視判斷。這是刻意的 —— 這條線上前後兩份
文件(#118 與 ADR-0003)都因為「看起來像」而下了錯誤結論。

**但光是「量」還不夠。** 本 ADR 的初稿在第 5 項就犯了第三次同類錯誤:量了 Apple,
卻拿**使用者提供的截圖**當我們這邊的現況 —— 那張圖出自舊 build,量到的是一個早已被
移除的描邊。正確的作法是**兩邊都量當前狀態**:Apple 量截圖、我們量剛建置出來的畫面。
差一步就會得到方向完全相反的結論。

**而且量在哪裡也算數(#169 補上的第四課)。**

> **模擬器不可用於驗證 LiquidGlass 材質。** 模擬器不渲染材質自身的邊緣光。同一個
> build,模擬器量到「材質不產生邊緣」(差 0),真機量到 +125。凡是玻璃材質的外觀
> ——邊緣光、折射、材質在不同背景上的顯形程度 —— **模擬器數值一律不得作為驗收
> 依據**,只能用來驗「我們自己畫上去的東西」(描邊、填色、幾何),那一層兩邊一致。

前後三輪在同一條線上判斷錯誤:#118 與 ADR-0003 是「沒量就下結論」,PR #163 與
PR #155 是「量了,但量在模擬器上」。**量測本身不夠,還要量在對的地方。**
