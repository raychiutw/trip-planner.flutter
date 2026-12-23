# 編碼規範

本檔是 `code-review` **Standards 軸的主要依據** —— 審查程式碼是否符合本 repo 慣例時以本頁條文為準,不要只讀連結。條文都附程式碼行號,行號會漂,但**規則本身以本頁為準,個別位置以 `lib/` 為準**。

搭配讀:

- UI／UX 變更另須一併讀 [`DESIGN.md`](DESIGN.md) —— 見〈UI 規範〉,那裡說明兩份文件的分工
- 領域詞彙見 [`GLOSSARY.md`](GLOSSARY.md);同一個東西有多種叫法時以它為準
- 「為什麼是這樣」見 [`docs/adr/`](docs/adr) —— 本頁只寫規則,不寫決策脈絡
- 貢獻流程、環境設定與 PR 規矩見 [`CONTRIBUTING.md`](CONTRIBUTING.md)

規則有異動改本頁。**工具已經強制的東西不寫進來**(lint、守門測試、CI)—— 那些交給機器,審查不必再看一遍。

## 分層與依賴方向

單向依賴鏈（上層可用下層，反向禁止）：

```
features/ → ui/ → app/ → api/ → models/ → theme/
```

> 註:`AGENTS.md` 與 `CLAUDE.md` 早期版本的依賴鏈漏了 `lib/ui/`(`Tp*` 共用 widget,11 個檔),以本節為準。

規則：

- 新增 import 前先確認方向。下層檔案出現指向上層目錄的 `import '../<上層>/...'` 一律退回。
- `models/` 是純 Dart：`lib/models/` 內**不得出現任何 `package:flutter` import**（含 `flutter_riverpod`、`flutter_secure_storage`）。目前實測零命中，這條是硬邊界。
- `theme/` 不依賴專案內任何其他層。只允許 `package:flutter/material.dart` 與 theme 內部互引（`lib/theme/app_theme.dart:1,3`、`lib/theme/tokens.dart:1`）。
- `api/` 不得 import `package:flutter/*`（無 widget、無 `BuildContext`）。允許的 Flutter 生態套件僅限 `flutter_riverpod`（`lib/api/providers.dart:4`）與 `flutter_secure_storage`（`lib/api/session_store.dart:4`、`lib/api/oauth/oauth_token_store.dart:6`）。純 Dart 的密碼學套件 `pointycastle`（DPoP 軟體金鑰，`lib/api/dpop/`，ADR-0015）不屬 Flutter 生態套件，可在 `api/` 使用。非機敏 App 偏好的抽象介面留在 `lib/api/settings_store.dart`，平台 `shared_preferences` 實作放在 `lib/app/shared_preferences_settings_store.dart`，由 `lib/main.dart` 組裝。PR 若在 `api/` 引入 `material.dart` 即違反。
- `ui/` 的 widget 不得 import `features/`。共用 widget 需要資料時由呼叫端以參數傳入，不自行 watch feature provider。

### `lib/api/cache/` 的位置

- `api/cache/` 是 `api/` 的**內部子層**，不是獨立一層。整個目錄零 `package:flutter` import。
- 上層取用快取只走兩個入口：`cacheStoreProvider`（`lib/api/providers.dart:31`）與 `ApiClient`（`lib/api/providers.dart:33-43`）。
- `features/` 只可 import 抽象介面 `api/cache/cache_store.dart`（現況：`lib/features/offline/conflict_resolve_sheet.dart:7`、`lib/features/offline/offline_sync.dart:8`）。**不得 import 具體實作** `drift_cache_store.dart` / `sembast_cache_store.dart` / `optimistic_patchers.dart` / `rebase_merge.dart`。具體實作只在 `lib/main.dart:79-100` 被組裝並 override 進 `cacheStoreProvider`。

### 兩個既有例外（不得擴大）

- `lib/app/router.dart` 是唯一允許 import `features/` 的 `app/` 檔（composition root，需要 27 個 screen 建路由表；`lib/app/router.dart:10,21`）。新增其他 `app/` 檔 import `features/` 一律退回。
- `ui/` 對 `app/` 的唯一允許依賴是 `app/accessibility_scope.dart`（`lib/ui/tp_glass_surface.dart:4`、`lib/ui/tp_horizontal_selector.dart:7`、`lib/ui/tp_root_scaffold.dart:6`）。`ui/` import 任何其他 `app/` 檔即違反。反向 `lib/app/adaptive.dart:17-19` import `ui/` 則符合鏈方向。

## Provider 與測試 seam

### Provider 鏈

`bearerTokenSourceProvider`／`cacheStoreProvider` → `apiClientProvider` → `authRepositoryProvider`／`accountRepositoryProvider`／`tripRepositoryProvider`／其餘 repository；`authRepositoryProvider` 與 `accountRepositoryProvider` 供 `authStateProvider`（全 app 認證 SoT）使用，後者再驅動 `appRouterProvider`（經 `refreshListenable` 橋接 authState 變化）。

- 測試 override 鏈上任一節點即可替換全部下游。**優先 override 最靠近被測畫面的那一節**：測 screen override repository provider，不要 override `apiClientProvider` 再去 mock HTTP。
- production code 不得為了「方便測試」新增 provider。既有節點已足夠當 seam。

### 行程詳情 family

- `trip`／`days`／`notes`／`entry`／`segments` 一律用 **`StreamProvider.family`**，不是 `FutureProvider.family`（`lib/features/trip_detail/trip_providers.dart:16,32,49,57,125`）。
  > 修正：早期 `AGENTS.md` 曾寫成 `FutureProvider.family`，那是過期敘述。改 `StreamProvider` 是為了 SWR 兩段式發射（stale → fresh，見同檔 `:11-13` 註解），改回 `FutureProvider` 會直接砍掉離線 stale 那一段。測試對應寫法是 `Stream.error(...)` / `Stream.value(...)`（`test/features/favorites/favorites_screen_test.dart:449-452`）。
- timeline／map／notes 三畫面 watch **同一個 family 實例**共用 fetch：`trip_timeline_screen.dart:209-210`、`trip_map_screen.dart:129`、`trip_notes_screen.dart:141`。新畫面要行程資料時 watch 既有 family，**不得自行呼叫 `tripRepository.fetch*` 重打 API**。
- 寫入後刷新一律 `ref.invalidate(tripXxxProvider(tripId))`，不是重呼叫 repository（範例：`lib/features/trips/edit/edit_trip_controller.dart:244-245`）。

### family Notifier 的參數注入

- family Notifier 取自身參數走 **constructor 注入**：`CollabController(this.tripId)` + `NotifierProvider.autoDispose.family<CollabController, CollabState, String>(CollabController.new)`（`lib/features/trips/collab/collab_controller.dart:80,216-217`）。
- **禁止 `ref.$arg`**。它是 `@internal`，會噴 `invalid_use_of_internal_member` warning，直接違反「`flutter analyze` 零 error／warning」的完成定義。
  > `lib/` 與 `test/` 全域 grep `$arg` 零命中,規則目前無違反者。

### 測試 seam 寫法

- **overrides 一律以 list literal inline 傳入 `ProviderScope`**：`overrides: [xxxProvider.overrideWithValue(mock)]`。flutter_riverpod 3.x 未匯出 `Override` 型別，不得宣告 `List<Override> overrides = ...` 抽成變數。實測全 repo 零 `List<Override>` / `<Override>[`。
- **只驗證靜態 provider error 呈現時，關掉自動重試**：`ProviderScope(retry: (retryCount, error) => null, overrides: [...], child: ...)`。少了它，error 態會被自動重試蓋掉而 flake。驗證自動重試或手動／自動重試互動時，保留被測的 retry 政策，以可控制的來源事件及讀取次數驗證行為。
  範例：`test/features/trips/collab/collab_screen_test.dart:34`、`test/features/favorites/favorites_screen_test.dart:446`、`test/features/trip_detail/trip_timeline_screen_test.dart:294`。
- **產品的自動重試政策是 `appProviderRetry`（`lib/app/provider_retry.dart`）**：最多重試兩次、約 2 秒內交給使用者原地重試，4xx 不重試；根 `ProviderScope` 必須帶它（`test/app/provider_retry_test.dart` 守門）。不要讓畫面在失敗後長時間停在載入中。
- 只 override 到 repository 層，`api/` 測試用 `http_mock_adapter` + `InMemoryOAuthTokenStore`，不碰 `SecureOAuthTokenStore` 的真平台通道。

## API 層規範

### ApiClient 是唯一出口

- 所有 HTTP 存取一律走 `ApiClient` 的方法（`get` / `post` / `put` / `patch` / `delete` / `sendMutation` / `getTextStream`）。不得用 `client.dio` 自己發 request —— 繞過去就同時失去 Bearer、錯誤轉換、重試與快取。
- OAuth token 端點（`OAuthRepository`）自帶 Dio，不經 `ApiClient`；其餘 HTTP 一律走 `ApiClient`。

### 認證 header：Bearer 或 DPoP

`_authHeadersFor()`（`lib/api/api_client.dart`）只做一件事：`BearerTokenSource` 回非空 token 就帶 `Authorization`，否則不帶任何認證。來源同時是 `DpopKeyProvider` 且回得出金鑰（token 綁定金鑰）時用 `DPoP <token>` 並**每個請求重新簽** proof（`DPoP` header，含 `htm`／`htu`／`ath`、唯一 `jti`，ADR-0015），否則用 `Bearer <token>`。**不送 `Cookie`、不送 `Origin`**（ADR-0014）。repository 與畫面層都不得自己拼這些 header。

收到 400 `invalid_dpop_proof` 且回應有 `Date` 標頭時，`ApiClient` 會記下時差並用校正後的時間重簽、只重試一次。

### origin 常數

- `kTriplineOrigin` 是 `String.fromEnvironment('TRIPLINE_API_ORIGIN', defaultValue: <新 api 正式站>)`（`lib/api/api_client.dart` 的 `kTriplineOrigin`；網頁版網域是另一個常數 `kTriplineWebOrigin`，不可混用）。不得改回字面常數，本機後端靠 `--dart-define` 覆寫。
- origin 決定 base URL（`'$origin/api'`）；換後端只改這個設定值（認證也要一併對應，見 ADR-0014、ADR-0015）。
- origin 必須是純 origin：不含 `/api` 路徑、無結尾斜線（有測試守：`test/api/api_client_test.dart:430`）。


### 重試：三條分支共用「同參數重送一次」

`_send()` 與 `_getTextStream()` 共用 `lib/api/retry_policy.dart` 的 `decideRetry()` 純決策，由 `isRetryAttempt` 限制**最多一次**：

1. **429** — 僅 `GET`／`HEAD`。讀 `Retry-After` 等待後重送一次。
2. **edge block page** — 2xx（非 204）但 `Content-Type` 含 `text/html` 視為 CDN 攔截頁（`ApiClient._isEdgeBlockPage`），重試條件與 429 相同。重送後仍是 block page → 丟 `ApiError(code: 'SYS_UPSTREAM_UNAVAILABLE')`，`status` 是原本那個 2xx。
3. **Bearer 401** — `auth.useBearer` 且 `_bearerSource.refresh()` 回 true 才重送，**不分 method**：一般 `POST`／`PATCH`／`DELETE` 一樣會被重送一次。`refresh()` 回 false → 直接丟 `ApiError(401)`。

- SSE 串流版 `_getTextStream()` 走同一份決策；遇 429／攔截頁要先釋放回應串流再等待。改決策時驗證一般請求與 SSE 兩個站點。
- `ApiClient` 統一將 429 轉 `ApiError` 並保留 `Retry-After`（註冊等不重送的 429 要告訴使用者等多久），將攔截頁轉 `SYS_UPSTREAM_UNAVAILABLE`。
- 429／edge block **不重送 mutation**（`test/api/api_client_test.dart:228`、`:358`）；Bearer 401 refresh 則會。「mutation 絕不 retry」是錯的說法，不要寫進註解或文件。
- 離線佇列重播**不是** retry：只有帶 `OfflineOp` 的 mutation 才進佇列，重連後由 `OfflineSyncEngine.flushQueue` 依序重送（`lib/api/cache/offline_sync_engine.dart`）。
- `parseRetryAfterSeconds`：delta-seconds 或 HTTP-date，一律 clamp 0–30 秒；缺漏／空／無效值回 1（`lib/api/retry_policy.dart`）。
- 動到任何一條重試分支，同一個 PR 必須改 `test/api/api_client_test.dart` 或 `test/api/api_client_bearer_test.dart`。

> **注意常見誤述**：「429 只 retry GET 一次；mutation 絕不 retry」漏了 edge block page 與 Bearer 401。看到這句話出現在註解或 PR 描述裡，以本節為準。

### 錯誤與空 body

- dio 的 `validateStatus` 全收，狀態碼判斷集中在 `_send()`（`lib/api/api_client.dart:79-80`）。不要在別處加 `validateStatus`。
- 非 2xx 一律 `throw ApiError.fromResponse(...)`（`lib/api/api_client.dart:824-826`）。repository 不得吞掉例外改回 `null`（唯一例外見下方 `currentUser()`）。
- `ApiError.fromResponse` 三層 fallback（`lib/api/api_error.dart:27-62`），依序：
  1. `{error: {code, message, detail}}` → 取 `code`／`message`／`detail`
  2. `{error: "字串", error_description: "..."}`（OAuth flat shape）→ `error` 當 code、`error_description` 當 message
  3. 都不符 → `code = 'HTTP_<status>'`、`message = 'HTTP <status>'`
- `detail` 一律截斷到 200 字（`lib/api/api_error.dart:64-67`）。原始 body 保留在 `payload`，`409` 的 `conflictWith` 等結構化資訊從 `payload` 取（`lib/api/api_error.dart:21-22`）。
- 204 與空 body（`null` 或空字串）一律回 `null`（`lib/api/api_client.dart:830-861`）。呼叫端回傳型別寫 `Future<void>` 或自行判 null，不得無條件 `as Map<String, dynamic>`。
- GET 遇連線層失敗（離線／逾時）且有本機快取時回快取而不丟。因此「拿到資料」不代表這次連上了網。讀取政策由 `CacheReadPolicy` 成套表達：`cached` 可回退並寫入快取，`networkOnly` 只接受網路回應但成功後更新快取，`noStore` 不讀不寫。待確認的 Day 刪除摘要用 `networkOnly`；工單、授權與衝突恢復等不宜留存的讀取用 `noStore`。不得再以 `fallbackToCache`／`writeCache` 兩個 bool 組合政策。

### repository 方法

- 每個 public 方法的 `///` 第一行必須寫出 HTTP method 與路徑，含關鍵約束（例：`lib/api/trip_repository.dart:151`、`:370`、`:385`）。沒有這行的新方法不予通過。
- 路徑參數一律 `Uri.encodeComponent`（`lib/api/trip_repository.dart:153`、`:376`、`:395`）；`dayNum`／`rowId`／`entryId` 這類 int 直接插值。
- `currentUser()` 遇 401 回 `null` 不 throw，其他狀態 rethrow（`lib/api/auth_repository.dart:249-257`）。這是唯一允許把 401 轉成 `null` 的方法，不要複製到別處。
- repository 不得自帶 `Origin`／`Cookie`／`Authorization`。
- 新增 endpoint 走 TDD：先 model 測試（紅）→ model（綠）→ repository 測試（`http_mock_adapter`）→ repository 方法。

### 後端契約細節

以下四條後端行為在程式碼裡只以註解存在，改動前先讀完：

- **兩套 OCC 不可混用。** `entryPoisVersion` 是 **string**，server 一律字串化，client 用 `.toString()` 收（`lib/models/entry.dart:151`），送出時是 `String?`（`lib/api/trip_repository.dart:793-797`），用於 master／alternates 的 POI 結構操作。`expectedVersion` 是 **number**，用於 entry meta、notes、segments 的 row-level OCC（`lib/api/trip_repository.dart:466-473`、`:623-636`）。不要把其中一個塞進另一個的位置。
- **筆記段名有兩套字。** `pretrip`／`emergency` 是 CRUD 的 **URL 段**（`NoteSection.name`，`lib/api/trip_repository.dart:376`、`:395`），但聚合 `GET /trips/:id/notes` 的 **response key 是 `pretripNotes`／`emergencyContacts`**（`lib/models/note_section.dart:1-2`、`lib/api/trip_repository.dart:81-86`）。離線樂觀 patch 打 response key，發 request 打 URL 段。另有第三套 `NoteGenerationType.pathSegment`（`tips`／`lodging-tips`／`emergency`）給 AI 生成與排除清單用（`lib/models/note_section.dart:25-29`、`lib/api/trip_repository.dart:446`、`:486`），三套互不相通。
- **停留點的 `startTime`／`endTime` 送空字串會 400。** 後端強制必填 `"HH:MM"`，web 型別標成選填是陷阱。加入行程的路徑一律宣告成 `required String`（`lib/api/favorites_repository.dart:43-57`）；沒有時間就不要送這個 request，別送 `''`。
- **`trips` 表無 `version` 欄位。** 更新行程走 **`PUT /trips/:id`**（不是 PATCH），diff-only 只送非 null 欄位，**不要送 `expectedVersion`**，衝突語意是 last-write-wins（`lib/api/trip_repository.dart:151-178`）。`destinations` 有給才全量替換：給 `[]` 是清空，不給是不動。

> 這四條原本散落在數份已刪除的舊文件裡,是後端行為的一手考證,無法從本 repo 的程式碼反推。上面每一條都已重新對 `lib/` 驗證並附行號。

## Model 與 fromJson 解析規則

- **手寫 immutable class**：`const` 建構子 + named 參數 + `factory X.fromJson(Map<String, dynamic> json)`。**model 的 JSON 解析不引入 codegen**（ADR-0013，`docs/adr/0013-hand-written-fromjson-no-codegen.md`）。repo 確實有 `build_runner`／`drift_dev`，但只服務 drift 快取層，全 repo 唯一產生檔是 `lib/api/cache/drift_cache_store.g.dart` —— 不要據此把 `json_serializable` 引進 `lib/models/`。
- `lib/models/` 是純 Dart，不得 import `package:flutter/*`；`fromJson` 內不得做 I/O 或非同步。
- **直接讀 camelCase key**（server `deepCamel()` 已轉），不做 snake_case 轉換。既有例外只有兩處：`lib/models/entry.dart:31`（`distanceM ?? distance_m`）、`lib/models/day.dart:89`、`:91`（`dayNum`／`day_num`、`dayOfWeek`／`day_of_week`）。新欄位不得再加 fallback；要加就要在 PR 說明後端為何沒轉。
- **數字一律經 `num`**：`(json['x'] as num?)?.toInt()` / `?.toDouble()`（`lib/models/entry.dart:30`、`:78-79`、`:89`）；必填數字用 `(json['id'] as num).toInt()`（`lib/models/entry.dart:141`）。出現 `as int` / `as double` 直接視為違反 —— server 同一欄位可能回 int 也可能回 double。
- **bool flag 接受 0/1 或 bool**：`json['x'] == 1 || json['x'] == true`（`lib/models/entry.dart:33`）。寫成 `json['x'] as bool?` 會永遠 false。
- **日期時間一律存字串，不轉 `DateTime`**，顯示層要用再 parse。實際格式：停留點 `startTime`／`endTime` 是 `"HH:MM"`（`lib/models/entry.dart:118-120`）、day `date` 是 `"YYYY-MM-DD"`（`lib/models/day.dart:69-70`）、航班 `departAt`／`arriveAt` 是 ISO8601 local datetime 字串、`createdAt`／`updatedAt` 是 `"YYYY-MM-DD HH:MM:SS"`（UTC，沒有時區標記；顯示一律用 `formatUtcTimestamp` 換成本地時間，不得截字串）。唯一 epoch 例外是移動段的 `computedAt`／`updatedAt`（int）。
- **list 欄位缺漏 → `[]`**：`(json['xs'] as List<dynamic>? ?? []).map(...).toList()`（`lib/models/entry.dart:156`、`lib/models/day.dart:98`）。
- **`sortOrder`／`version` 缺漏 → `0`**：`(json['sortOrder'] as num?)?.toInt() ?? 0`（`lib/models/entry.dart:143`、`:150`、`lib/models/day.dart:94`）。
- **enum 用 top-level `parseX(String?)` 解析，未知字串走安全預設，絕不 throw**。安全 = 偏向「還沒結束、繼續觀察」：
  - `parseTripNoteAiJobStatus` 未知 → `pending`（`lib/models/notes.dart:392-399`），不誤判為終止狀態。
  - `parseRequestStatus` 未知 → `processing`（`lib/models/trip_request.dart:7-12`），工單續 poll。
  - `parseNoteGenerationType` 未知 → `null`（`lib/models/note_section.dart:15-20`）。
- 衍生欄位可以在 `fromJson` 內算，但 fallback 鏈要寫成註解可讀：停留點 `title` = `displayTitle` → 正選 POI 名稱 → `（未選擇景點）`（`lib/models/entry.dart:136-139`）。
- **帶 `version` 的 model 走 OCC**：PATCH 必帶 `expectedVersion`（`lib/api/trip_repository.dart`）；409 `STALE_ENTRY` 時重抓 server 真相再套用，離線佇列的三方 rebase 走 `OfflineSyncEngine._tryRebase`，`expectedVersion` 由 `rebasedBody` 保留並換成新值（`lib/api/cache/offline_sync_engine.dart`、`lib/api/cache/flush_policy.dart`）。行程本身無 version，見上方後端契約細節。
- 每個新 model 至少一個 `fromJson` 測試，且必須含 edge case：欄位缺漏、int↔double、0/1 bool。fixture 用後端實際輸出，不要用猜的。

## 畫面撰寫規範

適用 `lib/features/**` 下所有 screen 與其私有 widget。

### Widget 型別與資料狀態

- 無本地 state 的畫面用 `ConsumerWidget`；有表單、`TextEditingController`、`ScrollController`、動畫或任何 `dispose` 需求的用 `ConsumerStatefulWidget`。目前 `lib/features/` 有 13 個 `ConsumerWidget`、46 個 `ConsumerStatefulWidget`，兩者都是常態，判準是「有沒有需要釋放的物件」，不是畫面大小。
- 所有 async 資料一律 `ref.watch(xxxProvider).when(data:, error:, loading:)`，三態都要有實體 UI，不得省略任一分支或用 `.value ?? fallback` 繞過。
- error 態必須提供 retry 入口，且 retry 動作要真的重抓資料。參考 `lib/features/trips/trips_list_screen.dart:464` 的 `_ErrorState(onRetry: () => ref.invalidate(myTripsProvider))`，元件本體在同檔 `:782`。只印錯誤字串沒有按鈕視為違反。
- loading 態用 `AppListLoadingSkeleton`（`lib/app/app_loading_skeleton.dart:6`）保留版型；不得只留空白或在頁面中央放單一 spinner。

### 取色與視覺階層

- Widget 取色只走 `Theme.of(context).colorScheme`。
- **不得直接引用 `TpSystemColorsLight` / `TpSystemColorsDark`**（`lib/theme/tokens.dart:4`、`:37`）。這兩組常數只供 `AppTheme` 工廠建立 Light／Dark／High Contrast 三套主題（`lib/theme/app_theme.dart:14-16`）。
- 柔褐 tint 是唯一品牌強調色，且**只上前景** —— 文字、字符、選取指示。除下列登記例外，不得把 tint 畫成框線或選取膠囊的底色；膠囊本身走中性語意層，tint 上在字符與標籤。
  - **登記例外（僅此五項，不得擴大）**：① `TpChip`（`lib/ui/tp_chip.dart`）選中態用 `primaryContainer` 填色加 `primary` 邊框，這是使用者決定保留的設計，未選用中性 `surfaceContainerHigh` 加 `outlineVariant`；其他元件的選取膠囊仍須走中性層。② `TpTapTarget`（`lib/ui/tp_tap_target.dart`）的鍵盤焦點框用 `primary` 2pt 外框，只在鍵盤操作時出現，屬焦點指示而非選取表達。③ `TpBrandHero`（`lib/ui/tp_brand_hero.dart`）是內容層的品牌區塊（#1879，依 HIG Branding 2026-09：品牌色放在會捲動的內容層，不放控制項），底色用 `primaryContainer` → `tintSubtle` 漸層、狀態格用 `tintFill` 實心；#1879 的其他內容層品牌區塊（每日色卡、行程色帶卡）在此項下逐一補登：每日色卡（`lib/features/trip_detail/widgets/day_card.dart`，底色同一組漸層、Day 序號方塊用 `tintFill` 實心，#1883）、行程色帶卡（`lib/features/trips/trip_card.dart` 上半部色帶，已結束改中性 `surfaceContainerHigh`）、行程一覽空狀態卡（`lib/features/trips/trips_list_screen.dart`）用同一組漸層；標題列、tab bar、列表列不得比照。④ 日期選擇器（`TpHorizontalSelector`，行程頁 Day 列與地圖 Day 列共用，`lib/ui/tp_glass_surface.dart` 的 date selector 配對）選中底用淡柔褐：一般 `primaryContainer`、提高對比／降低透明度改為 `primaryContainer` 疊在軌道色上的不透明色、地圖媒體背景上為深色 `tintBackground` 疊 `secondary` 的不透明色，前景維持柔褐（owner 2026-12-22 決定，對齊原型 A2-map 與 Web）；root tab bar（`TpNavigationGlassTabBar`，同檔）選中膠囊同樣是淡柔褐：一般、提高對比與降低透明度都是 `primaryContainer` 疊 `surface` 的不透明色、地圖媒體背景上同日期選擇器，字符與標籤柔褐、選中標籤對底 ≥4.5（owner 2026-12-22）；其他選取膠囊仍走中性層。⑤ 行程時間軸 rail（`lib/features/trip_detail/widgets/timeline_entry_tile.dart`）：連接線用 `primaryContainer`、節點空心（`surface` 底＋`tintFill` 2pt 外框，序號 `onPrimaryContainer`），整條 rail 不讀出，屬內容層的品牌結構線（owner 確認併入 #1883）；停留點卡、列表列與其他卡片不得比照畫柔褐框線。
- sheet 子樹的 `colorScheme` 由 `lib/app/adaptive.dart` 的兩個共用 host（compact `GlassModalSheetScaffold`、regular `GlassContainer`）各換成一次 `AppTheme.elevated(...)`（深色 palette 三階上移一階、淺色不變，`lib/theme/app_theme.dart`）。sheet 內的畫面照常取 `colorScheme.surface`／`surfaceContainerLow`，**不得**自己再算 elevated 色、再包一層 `AppTheme.elevated` 或寫死 `#1C1C1E`；sheet 以外的畫面不得引用 `AppTheme.elevated`。
- 唯一的 rainbow 例外是地圖逐日 pin／route 的 `kDayPinPalette`（`lib/features/map/map_style.dart:16`），取色一律經 `dayPinColor(dayNum)`（同檔 `:34`），不得自行 index。這是資料視覺化，不是 UI 分類色 —— 停留點卡片、收藏、設定列都不得靠彩色分類。
- 顏色不得是唯一資訊來源。階層用字重、留白與 separator 建立。
- 無 gradient 裝飾（例外 ③ 的內容層品牌漸層除外，一律用 `tpBrandGradient`）、無 emoji icon。

### 版面與寬度

- 依內容角色以 `AppAdaptiveContent`（`lib/app/adaptive_content.dart:18`）限寬，常數在同檔 `:5`：
  - `AppContentWidth.authCard`（`420`）—— shell 外的登入／註冊／密碼復原卡片
  - `AppContentWidth.form`（`720`）—— 表單、設定、共編、異動紀錄
  - `AppContentWidth.conversation`（`860`）—— 搜尋結果
  - `AppContentWidth.feed`（`920`）—— 卡片流
- 手機自然維持全寬，不需另外分支。畫面在寬螢幕撐滿全寬 = 沒包 `AppAdaptiveContent`。
- 根頁底部淨空一律用 `TpRootTabGeometry.clearance(context)`（`lib/theme/tokens.dart:113`），不得寫 magic number。root 捲動用 `TpRootScrollView`（`lib/ui/tp_root_scaffold.dart:237`）時它已經自己補了底部 inset（同檔 `:316`），不要再加一層。
- 最小 tap target `TpSpacing.tapMin`（`44`，`lib/theme/tokens.dart:88`）。icon-only 的 bar button 與列上動作必須有 `tooltip` 或 semantics label。

### 共用元件邊界

- 確認框、action sheet、搜尋列、日期／時間選擇、短暫通知一律重用 `lib/app/adaptive.dart`，不得在 feature 內重寫平台判斷。
- 標題與動作幾何來自 `TpRootScaffold`（浮動 header）或 `TpAppBar`（固定 bar），不自己建。
- **以下由 `test/ui/shared_ui_usage_test.dart` 機器強制，Standards 審查不必再看**：`lib/features/**` 不得出現平台 sheet API（`showModalBottomSheet` 等，只有 `lib/app/adaptive.dart` 能碰）、不得出現 `AppBar` 家族、不得讓 `TpRootScrollScaffold` 等已移除符號復活、地圖 SDK 只能從 `lib/features/map/map_canvas_mobile.dart` import。違反會直接紅燈。
- **唯一例外：`lib/app/app_lock_host.dart`** 位於 Navigator 之上（沒有 Navigator 也沒有 Overlay），`adaptive.dart` 的確認框與 `showAppNotice` 都用不了，所以它自繪提示框與橫幅。其他地方出現自繪確認框一律退回。
- 破壞性確認一律經 `showAppDestructiveConfirm`（`lib/app/adaptive.dart:249`），不得自己組 `showAppConfirm`；`test/app/destructive_confirm_audit_test.dart` 會阻止呼叫端直接設定 `isDestructive: true`。`source` 參數是必填且有語意：
  - `TpDestructiveConfirmSource.menu` —— 從 `TpMoreMenuButton`（`lib/ui/tp_more_menu.dart`）選單選中，確認走 action sheet
  - `TpDestructiveConfirmSource.direct` —— 左滑刪除、列上按鈕這類直接觸發，確認走 alert
  - 同一個動作同時掛在選單與左滑上時，`source` 由呼叫端各自傳，不得在 helper 內寫死（`lib/app/irreversible_action.dart:12`）
- 不可復原的動作（刪除行程、Day、停留點、筆記、分享連結）用 `confirmAndRunIrreversibleAction`（`lib/app/irreversible_action.dart:14`）或 `confirmAndDelete`（同檔 `:87`），它們一併處理執行中鎖定、成功通知與可重試失敗。
- 內容卡用 `TpContentSurface`（`lib/ui/tp_content_surface.dart:5`）。

### 通知與錯誤

- 成功／低風險結果用 `showAppNotice`（`lib/app/adaptive.dart:1191`）—— 頂部橫幅，約 2.5 秒自動消失，沒有動作按鈕。
- 真正的錯誤用 `showAppError`（`lib/app/app_feedback.dart:4`）—— 持續留在畫面上直到使用者關閉或重試。可恢復的錯誤必須傳 `onRetry`。
- 不得用 `showAppNotice` 或裸 `SnackBar` 報錯誤（一閃就消失）。

### 字體與溢位

- 不指定 `fontFamily`，沿用平台系統字、Theme 的 HIG 字階與 Dynamic Type。
- **不得以縮小字級處理溢位**。改用截行、換行或重排版面。
- 中文 `letterSpacing` 固定 `0`。全 App 不使用 Large Title；主分頁（行程一覽、分帳、收藏、Bot）沒有可見標題，頁面名稱用 `TpRootHeaderConfig.pageName` 給讀屏（`DESIGN.md` §4.1）。

### 路由與測試

- 掛正式路由改 `lib/app/router.dart`。行程子頁掛在 `/trips` branch 的 `:tripId` 底下。**複數 `/trips/:tripId` 才是真正建畫面的路由**；單數 `/trip/:tripId` 是 web 時代留下的 alias，由 `lib/app/legacy_aliases.dart` 的資料表轉向複數版。地圖 alias 由 `rootMapAlias` 導到 root `/map`，保留 trip／day／entry，不建立行程地圖子頁。一般行程子頁一律加在複數路徑下；path 參數從 `state.pathParameters` 取並以 `Uri.encodeComponent` 編碼。新增 web alias 時更新資料表及其純函式測試。
- shell 外的整頁（無 root tab bar）加在 `routes` 頂層、`StatefulShellRoute` 之外。
- 未登入時 shell 內的頁由 `lib/app/auth_redirect_policy.dart` 的 `authRedirect` 導到 **`/welcome`**，不是 `/login`。原始請求路徑保存在 `redirect_after` query。shell 外的新頁若要公開，必須加進同檔的 `publicShellOutsideRoutes`；shell 內（保留 root tab bar）的公開頁加進 `publicShellRoutes`（目前只有 `/bot`）。沒登記的同樣會導到 `/welcome`。
- widget test 要不 override `authStateProvider`（用假的 `AuthNotifier`），要不就用 `test/helpers/fake_oauth.dart` 的 `signedInOverrides()`／`fakeBrowserLoginOverrides()` 提供登入憑證與假的瀏覽器登入。沒登入憑證時 `authStateProvider` 直接是未登入，不會去打 `currentUser()`。
- 每個 screen 檔頭加 `///` library doc 說明畫面職責，格式照 `lib/app/router.dart:1-2`。

---

## 導覽玻璃與鍵盤

適用 `lib/ui/tp_glass_surface.dart`、`lib/ui/tp_app_bar.dart`、`lib/ui/tp_more_menu.dart`、`lib/ui/tp_root_scaffold.dart` 與任何會碰到玻璃或輸入欄位的畫面。

### 對比

- 導覽玻璃上的 15–17pt 文字（`titleLarge`／`titleMedium`／`bodyLarge`／`labelLarge` 17、`bodyMedium` 15）必須對**實際合成後**的背景達 4.5:1，不是對 token 的名目色。玻璃是半透明的，底下捲什麼過去就合成什麼。
- 100% 與 200% Dynamic Type 兩種字級都要驗；驗收方式是拿高對比黑白內容捲過浮動 header，確認下層字詞不可辨識且前景仍達 4.5:1。
- `Increase Contrast` 或 `Reduce Transparency` 任一開啟時，玻璃使用不透明系統背景。`tpResolveGlassSettings` 提供 alpha `1` 的語意色，`tpGlassQuality` 明確選擇 `GlassQuality.minimal`，避開 shader、折射與高光；不可只把 blur 歸零，1.x 的 `blur: 0` 仍是光學玻璃。兩個輸入各自以實際背景像素及操作測試驗證。
- 一般模式不描邊；只有 `Increase Contrast` 才補實心邊（`tpGlassEdgeColor`，`lib/ui/tp_glass_surface.dart:179`）。

### 材質語意

- 導覽材質只有兩種語意，由 `TpNavigationGlassRecipe`（`lib/ui/tp_glass_surface.dart:6`）表達：
  - `regular` —— 底下是文字內容
  - `platformView` —— 底下是平台視圖（地圖圖磚），走媒體暗化層
- 一般態沿用 liquid_glass_widgets 1.29.0 `GlassThemeData.ios27()` 的公開 theme 與材質預設，不保留舊 shader 的光照、色散、折射率或 blur 校準；明文偏離只有 `DESIGN.md` §16.2 記錄的項目 —— 四項 #319 真機決策：導覽玻璃 `fresnelStrength` 上限 0.5（`tpNavigationFresnelStrength`，ios27 預設較低時沿用預設）、`lightIntensity` 取 theme 預設的 0.35 倍（`tpNavigationLightIntensityScale`）、深色 `edgeAbsorption` 0.3（`tpNavigationDarkEdgeAbsorption`，淺色維持預設）與選單面板的 `tpMenuGlassSettings`（veil 與 blur）；以及導覽玻璃 blur 10（`tpNavigationGlassBlur`，ios27 預設 0.6）。遮蔽帶的 `ProgressiveBlur` maxSigma／falloff 與淡出延伸只住在 `TpRootBandMaterial`（`lib/ui/tp_root_scaffold.dart`），帶狀遮蔽一律走 `TpRootScaffold` 與 `TpRootPinnedAccessoryBand`，feature 不自組 `ProgressiveBlur`／`GlassScrollEdgeEffect`。**媒體暗化 alpha、Fresnel、光照強度、rim 暗化與選單配方都只能住在共用 `tp_glass_surface.dart` 的設定函式**（`lib/ui/tp_glass_surface.dart`）。feature 與各 chrome 元件不得自己 `LiquidGlassSettings(...)` —— 由 `test/ui/shared_ui_usage_test.dart` 機器強制。
- 選單面板（`GlassMenu.settings`）一律用 `tpMenuGlassSettings`，不得直接改用 `tpNavigationGlassSettings`。選單保留 blur 24 與獨立不透明容器降級；依 `DESIGN.md` §16.2 的參考圖決策，深色共用導覽玻璃底色，淺色保留白色 72%，不得在 feature 額外加白膜。
- `platformViewBackdrop` 只表示「底下是平台視圖」的相容合成路徑（`lib/ui/tp_glass_surface.dart:241`、`:262`、`:282`），它決定 backdrop 怎麼合成與要不要上暗化層 —— **不代表「內容是不是文字」**，也不是可讀性的開關。判準是底層 widget，不是內容型別：由 `TpMediaBackdropScope`（`lib/ui/tp_glass_surface.dart`）宣告一次 —— root shell 依目前分支是不是 `/map`、行程地圖畫面自己宣告 `true`、root 地圖的空／載入／錯誤狀態蓋回 `false` —— header、帶狀遮蔽、bottom accessory、root tab bar 各自讀 scope，不手傳 bool、不用 tab 索引猜（守門測試在 `test/ui/shared_ui_usage_test.dart`）。
- 玻璃上的字符與文字走 `tpBarForeground(context, onMedia:)`（`lib/ui/tp_glass_surface.dart:121`），**不得用 app 的明暗模式判斷** —— 地圖圖磚在深色模式下仍是亮的。
  導覽玻璃語意組裝靠 `IconTheme`／`DefaultTextStyle` 往下傳前景，但 theme 的 `textTheme` 每個字階都自帶 `onSurface`：玻璃上的 `Text` 一旦指定 `textTheme.xxx` 作 style，就會蓋掉媒體前景（#319 淺色地圖標題黑字）。要用字階就明確帶回 bar 前景（`IconTheme.of(context).color`，`lib/features/trips/trip_title_button.dart`）。行程標題仍是目前行程資訊，單一行程停用的只是切換，不可讓它的資訊前景跟著按鈕停用態降淡；一般停用動作照常降階。可讀性回歸檢查最終渲染的文字色，不只讀 widget 或按鈕 style（現行手法是讀 `RenderParagraph` 的有效 style，`test/ui/tp_map_controls_legibility_test.dart`）。
  媒體上的日期選擇器依 ADR-0004 可讀性更正，軌道維持 `tpMediaControlBackground` 的 70% 中性底配不透明 `onSurface`（選中 Day 的淡柔褐底見「取色」例外 ④）。帳號與定位依後續透明度更正，使用共用 `tpMediaIconGlassSettings` 的 45% 黑色填色配 `tpBarForeground`，圖示須對實際合成背景達 3:1。承載文字的膠囊（行程下拉、底部景點）用 `tpMediaTextGlassSettings`，底色與日期選擇器同為 `tpMediaControlBackground`，文字須對實際合成背景達 4.5:1（#716）。各項均保留獨立不透明降級。這些是產品色彩策略，不改其他媒體表面的 35% 暗化或 shader 光學參數。
- 玻璃只用於功能層：root tab bar、浮動 header、bottom accessory、sheet、選單。內容層一律實色 grouped surface。停留點卡、備選 POI 卡、設定 group 不套 glass。不得 glass 內巢狀 glass。

### 鍵盤

- 單一政策，不建立每頁專屬 helper：
  1. 可捲動的表單與搜尋結果設 `keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag`。
  2. tap-outside 收合由 app root 的 `AppKeyboardDismissRegion`（`lib/app/adaptive.dart:23`）統一提供，掛在 `MaterialApp.router` 的 `builder`（`lib/main.dart:163`）。
  3. 欄位附屬的清除、麥克風、送出、日期／時間按鈕用 `TextFieldTapRegion` 包住，避免點控制項時先誤收鍵盤。
- **feature 不得再包一層 `AppKeyboardDismissRegion`** —— root 已經包了，重複包會疊出兩層 gesture listener。同理，root 捲動走 `TpRootScrollView` 的畫面不必自己設 `onDrag`，它已經設了（`lib/ui/tp_root_scaffold.dart:310`）；只有不屬於這些共用容器的捲動視圖才在 feature 層自己設（如 `lib/features/trip_detail/widgets/entry_edit_sheet.dart:579`）。
- 收鍵盤**只准做一件事：`unfocus()`**。不得清空文字、觸發 submit、改 dirty state、關閉 sheet 或取消進行中的 request。實作是 `intent.focusNode.unfocus()`（`lib/app/adaptive.dart:35`）與 `FocusManager.instance.primaryFocus?.unfocus()`（同檔 `:43`），且 `ScrollStartNotification` 回傳 `false` 不吞通知。
- 拖曳才收，不是任何捲動都收：`notification.dragDetails != null` 才 unfocus（`lib/app/adaptive.dart:42`）—— 程式化捲動（scroll-to-day、scroll-to-top）不得收鍵盤。

---

### 已知既有債（不是許可）

「不直接引用 `TpSystemColorsLight`／`TpSystemColorsDark`」這條目前有 3 處 feature 違反,都是取語意 success 色 —— `lib/features/auth/welcome_screen.dart`(兩處:功能卡、信箱已驗證提示,後者原在已移除的登入頁)、`lib/features/invite/invite_screen.dart`。**新程式碼不得比照辦理**;審查看到既有的三處不算新違規。

## UI 規範

**`DESIGN.md` 是本 repo 的第二份 standards source。** `code-review` 的 Standards 軸除了本檔,**必須一併讀取根目錄 `DESIGN.md`**(Tripline iOS HIG 規範,約 360 行,含「HIG 必須／HIG 建議／Tripline 決策」三級強制標記)。任何動到 `lib/ui/`、`lib/features/`、`lib/theme/`、`lib/app/adaptive.dart` 的 diff,兩份文件都要對。判讀強制等級:`DESIGN.md` 標「HIG 必須」= release blocker,標「HIG 建議」的偏離要在 PR 說明補一筆理由,標「Tripline 決策」= 不得單方面改動。

**條文一律以 `DESIGN.md` 原文為準,本節不複述** —— 刪除動線(§12)、Accessibility release gate(§18)、驗收矩陣(§19)都在那裡,審查時直接讀那份。本節只補一件 `DESIGN.md` **沒有**的東西。

### 動作動詞的圖示與顏色

`DESIGN.md` 只在 §4.1 泛稱「destructive action 使用 system destructive role」,沒寫圖示與顏色。以下由程式碼歸納。四個動詞的**語意定義在 [`GLOSSARY.md`](GLOSSARY.md#動作動詞)**(新增／加入／移除／刪除),本節只規範對應的圖示與顏色,兩者一起看才完整。

| 動詞 | 圖示 | `TpActionItem.role` | 顏色 |
|---|---|---|---|
| 新增 | `CupertinoIcons.add` / `add_circled` | `normal` | `scheme.onSurface` |
| 加入 | 帶 `plus` 的**範圍專屬**符號(`calendar_badge_plus`) | `normal` | `scheme.onSurface` |
| 移除 | 帶 `minus` 的範圍專屬符號(`person_badge_minus`) | `destructive` | `scheme.error` |
| 刪除 | `CupertinoIcons.delete` | `destructive` | `scheme.error` |

- 顏色不手寫,由 `role` 推導 —— `lib/ui/tp_more_menu.dart` 的選單項目是唯一的映射點(`destructive` → `scheme.error`,否則 `scheme.onSurface`)。diff 裡出現寫死的紅色或 `foregroundColor:` 覆寫選單項目顏色 = 違反。
- 新增／加入用 `add` 系列且 `role` 維持 `normal`;移除／刪除用 `minus`／`delete` 且 `role` 必為 `destructive`。動詞與 role 不匹配(例如「加入」配 `destructive`)= 違反。
- 選單項目(`TpMoreMenuButton`)一律要 `icon`;action sheet 專用項目一律**不給** `icon`(給了也畫不出來,見 `lib/ui/tp_action_item.dart:22`)。
- 快捷動作(`TpMoreMenuButton.quickActions`)同樣一律要 `icon`,短文字的完整名稱以 `semanticLabel` 補齊(「共編」→「共編設定」);顏色、停用、選取與去重都沿用清單項目的同一套規則,不另寫。
- **值選項不給 `icon`**:地區、分類、排序、成員角色這類互斥的「目前值」只用 `selected` 勾選標示(`lib/features/favorites/explore/explore_screen.dart` 的 `_regionPill`、`lib/features/trips/trips_list_screen.dart` 的 `_buildSortMenuAction`)。同一組內要一致 —— 不能有的值有字符、有的沒有。動作才配 `icon`,且同一動作全 App 同一字符:分享 `share`、共編 `person_2`、AI 相關 `sparkles`、匯出 `square_arrow_down`、異動紀錄 `clock`。
- 內容卡與內容列上的「⋯」用 `TpMoreMenuButton(plain: true)`(`lib/ui/tp_more_menu.dart`),長按同一張卡以 `TpMoreMenuController.open` 開同一份選單;適用行程卡、收藏卡、停留點卡、共編成員列、分享連結列與筆記列。feature 不得自組 `IconButton` 開 `showAppActionSheet` 當卡片選單;也不得為了有東西可錨定而放看不見但可聚焦的空按鈕 —— 沒有動作的對象就不放入口。
- 自訂觸發器(`triggerBuilder`)可以是 chip 等需要 `Material` 的元件;overlay 內的複本由 `TpMoreMenuButton` 固定成頁面觸發器的尺寸並提供透明 `Material`,feature 不必自己包。
- 破壞性項目放在 `actions` 陣列尾端,且 `dividerBefore: true`(`lib/features/trips/trips_list_screen.dart:666`、`lib/features/trips/collab/collab_screen.dart:230`、`lib/features/favorites/favorites_screen.dart:469`)。
- 圖示走 `CupertinoIcons`。`Icons.*`(Material)只在沒有對應 Cupertino 符號時使用(現存例外:分享連結「撤銷」的 `Icons.link_off_outlined`,Cupertino 沒有 link-off;`travel_pill.dart` 的交通工具圖示〔步行、開車、計程車、公車、火車、電車、飛機、船、單車、路線〕,Cupertino 沒有成套對應,整組維持 Material 以免同一排風格混用;root tab bar 的 Bot 分頁用 `Icons.smart_toy_outlined`／`Icons.smart_toy`〔`root_tabs.dart`〕、筆記列「交還 Bot 維護」選單與「Bot 維護」標記用 `Icons.smart_toy_outlined`〔`trip_notes_screen.dart`〕,Cupertino 沒有機器人符號)。`test/ui/material_residue_guard_test.dart` 守住已收斂的檔案與例外清單。進度指示器一律 `CircularProgressIndicator.adaptive()`。**`CheckboxListTile` 登記為例外**（匿名分享建立與編輯、註冊隱私同意、開發者應用 scopes 共 4 處）：iOS 對應的 Switch 是即時生效的開／關，會把「我同意」或「勾選項目」變成設定開關，語意不同，故維持核取方塊；其餘多選列表改走圓形選取。
- **Material 控制項改走 Tp 元件**(`lib/ui/`;`test/ui/material_residue_guard_test.dart` 守住全 `lib/` 不得再出現原生版本):

  | 不得使用 | 改用 | 備註 |
  | --- | --- | --- |
  | `Checkbox` | `TpSelectionCircle` | 選取模式的圓形勾選,語意 checked,點擊區 44pt |
  | `FilterChip`／`ChoiceChip`／`ActionChip` | `TpChip` | 選中以 `primaryContainer` 填色加 `primary` 邊框(見「取色與視覺階層」登記例外),無勾選圖示 |
  | 唯讀資訊標籤(狀態、數量、時間、分類)拿 `TpChip(onPressed: null)` 充數 | `TpTag` | 非互動:語意為純文字(非 button、無停用狀態)、文字不降透明度、可換行;`emphasized: true` 為重點(`primaryContainer` 底、無 `primary` 邊框)。可點或可選取才用 `TpChip` |
  | `SegmentedButton` | `TpSegmentedControl` | 自繪 sliding 樣式(軌道加滑動 thumb),每段 44pt、可聚焦、減少動態效果時 thumb 不滑動,僅限 2~4 項互斥選項 |
  | `DropdownButton`／`DropdownButtonFormField` | `TpPickerField` | 點擊開 action sheet,目前值打勾;行內用 `compact: true`;`value` 不在選項內時顯示 `placeholder` |
  | `LinearProgressIndicator` | `TpProgressBar` | Cupertino 沒有線性進度,以 `colorScheme` 自繪;外層已有標籤或緊鄰文字時 `semanticLabel: null` |
  | `TpStateView`／衝突解決 sheet 的 `FilledButton` | `TpFilledButton` | 底層 `CupertinoButton`;`tonal: true` 為次要選項 |
  | 設定／清單類頁面自組 `Card` | `TpGroupedSurface` | 登入裝置、已連結應用、開發者應用三頁已收斂;錯誤面板用 `color: errorContainer` |

  **Tp 控制項的共同契約**：`TpChip`／`TpSelectionCircle`／`TpPickerField`／`TpSegmentedControl` 的點擊、鍵盤焦點（Enter／Space 啟動）、selected／checked／enabled 語意與 44pt 最小點擊區一律走共用的 `TpTapTarget`，不得各自複製 `Semantics`＋`GestureDetector`。停用靠 `onTap == null` 讓語意回報 `enabled: false`，視覺變淡用 `TpDisabled`（`lib/theme/tokens.dart`）的 alpha，不得只靠 `Opacity`＋`IgnorePointer`。動畫在 `MediaQuery.disableAnimationsOf` 為 true 時必須關閉，`AnimationController` 的啟停放在 `didChangeDependencies`／`didUpdateWidget`，不在 `build` 內產生副作用。這些元件不得為測試額外開 key 參數，測試以文字或語意定位。

  **登記例外(Cupertino 沒有合理對應,不硬換)**:`CheckboxListTile`(分享的「匿名分享」新增與編輯各一、註冊的隱私同意、開發者應用的 scope 勾選,共 4 處)是表單內的獨立 opt-in 選項,不是選取模式;iOS 的對應是 `Switch`,但語意由「勾選同意」變成「開關」,需產品決定,故維持原樣。其餘頁面的 `FilledButton`／`Card` 由 `AppTheme` 的 `filledButtonTheme`／`cardTheme` 統一外觀,尚未逐頁遷移。

  **固定色碼例外**：分享頁 QR code（`lib/features/trips/share/share_screen.dart` 的 `_ShareQrCode`）使用固定的深色前景（`0xFF1D1813`）與白色底，不隨 `colorScheme` 或深色模式變化。掃描器需要穩定的高對比，反色或套 tint 會降低辨識率；這是唯一允許在 widget 內寫死色碼的位置之一（另一處為地圖 pin palette）。

## 測試規範

### 檔案擺放

- 測試目錄鏡像 `lib/` 的分層：`test/models/`（純 `fromJson` 與 edge case，不 import Flutter widget）、`test/api/`（`ApiClient` 與 repository，mock HTTP 層）、`test/features/<feature>/`（widget test + `ProviderScope` override）。
- 另有四個不鏡像 `lib/` 的橫向目錄，新測試要放對：`test/app/`（router、adaptive、全 app 行為）、`test/ui/`（`lib/ui/` 共用元件）、`test/flows/`（跨畫面流程與 HIG 回歸矩陣）、`test/platform/`（建置設定、原生 key 檢查）、`test/docs/`（文件連結守門）。
- 檔名一律 `<被測物>_test.dart`。**共用的契約 suite 不加 `_test` 後綴**，否則 runner 會單獨跑它 —— 例：`test/api/cache/cache_store_contract.dart`，由 `test/api/cache/in_memory_cache_store_test.dart:3` 與 `test/api/cache/drift_cache_store_test.dart:4` 各自 import 後套用。
- 新增 `CacheStore` 實作 → 必須掛上 `cache_store_contract.dart` 的共用契約，不可只寫自己的測試。

### 測試替身

- **測試中不得使用 `SecureOAuthTokenStore` 的預設 `FlutterSecureVault`**（走平台 channel，會丟 `MissingPluginException`）。一律用 `InMemoryOAuthTokenStore`（`lib/api/oauth/oauth_token_store.dart`，正式碼提供的測試替身，行為與正式版一致：不保留 access token）；要測 Keychain 行為時注入假的 `SecretVault`（見 `test/api/oauth/secure_token_store_test.dart`）。
  - `oauthTokenStoreProvider` 預設就是記憶體版，App 於 `main()` override 成 `SecureOAuthTokenStore`。
- api 層測試 mock **HTTP 層**，不 mock repository：`http_mock_adapter` 的 `DioAdapter`（`test/api/api_client_test.dart:73-74`）。
  - `DioAdapter` 無法對同一 request 簽章依序回不同 response（429 → 200 的 retry 測試）。需要序列回應時自寫 `HttpClientAdapter`，樣板見 `test/api/api_client_test.dart:15-39` 的 `SequencedResponseAdapter`。
- **不要在 `Dio(BaseOptions(...))` 設 `baseUrl`。** `ApiClient` 建構子第 `lib/api/api_client.dart:78` 行無條件覆寫成 `'$origin/api'`，任何在 `BaseOptions` 設的 `baseUrl` 都會被丟掉。要改 base 一律走 `ApiClient(origin: ...)`。
- api 測試的 mock path 寫「`<origin>/api` 之後的相對路徑」：`dioAdapter.onGet('/my-trips', ...)`，不是完整 URL。

### Provider override

- 資料 provider 是 **`StreamProvider`**，override 要回 `Stream`，不是 `Future`：
  - `myTripsProvider`（`lib/app/my_trips.dart`）→ `myTripsProvider.overrideWith((ref) => Stream.value(fakeTrips))`（用例：`test/features/trips/trips_list_screen_test.dart:150`）。
  - `tripDetailProvider` / `tripDaysProvider` / `tripNotesProvider` 是 `StreamProvider.family`（`lib/features/trip_detail/trip_providers.dart:16,32,49`）→ `tripDaysProvider.overrideWith((ref, tripId) => Stream.value(fakeDays))` 一次覆寫所有 key。
- 驗證行程清單或日期重試時，override `tripRepositoryProvider` 並控制 `watchMyTrips()`／`watchDays(tripId)` 的來源串流，保留正式 `myTripsProvider` → `myTripsRetryProvider`、`tripDaysProvider(tripId)` → `tripDaysRetryProvider(tripId)` 追蹤鏈。直接 override 資料 provider 會繞過 `StreamRetryCoordinator.track()`，使重試 Future 無法隨來源 error／done／取消完成；一般只驗證資料呈現的測試仍可直接 override 資料 provider。
- flutter_riverpod 3.x 未匯出 `Override` 型別 —— overrides 直接在 `ProviderScope` / `ProviderContainer` 建構處以 list literal 傳入，不要宣告 `List<Override>` 變數。
- 需要登入狀態的畫面：override `authStateProvider`，用一個 `extends AuthNotifier` 且只覆寫 `build()` 的假 notifier：

  ```dart
  class _FakeAuthNotifier extends AuthNotifier {
    _FakeAuthNotifier(this._fixedUser);
    final UserInfo? _fixedUser;
    @override
    Future<UserInfo?> build() async => _fixedUser;   // null = 未登入
  }
  // authStateProvider.overrideWith(() => _FakeAuthNotifier(user)),
  ```

  現行用例：`test/app/router_test.dart:62-69,162`、`test/features/trips/trips_list_screen_test.dart:22-29`。
- 需要在測試中主動操作 router（`container.read(appRouterProvider).go(...)`）時，用 `ProviderContainer` + `UncontrolledProviderScope`，並 `addTearDown(container.dispose)`（`test/app/router_test.dart:160-186`）。

### widget test

- 畫面的 mutation 互動用 mocktail mock 整個 repository，斷言 `verify(() => mock.deleteTrip('okinawa-trip-2026')).called(1)`（`test/features/trips/trips_list_screen_test.dart:864-866,906-908`）。
- **mutation stub 一律 `thenAnswer((_) async {})`**，漏掉會丟 `Null is not a subtype of Future`（例：`test/features/trips/trips_list_screen_test.dart:1391`）。
- 導航斷言鋪假 `GoRouter` 探針路由，不掛真路由表：目的地 route 只回一個帶識別字串的 `Scaffold`，用 `expect(find.text('detail:okinawa-trip-2026'), findsOneWidget)` 收尾（樣板：`test/features/trips/trips_list_screen_test.dart:93-126`）。
  - 自建 `GoRouter` 一律 `addTearDown(router.dispose)`（`test/features/shell/app_shell_test.dart:259-260`）。
- **畫面上有永不停止的動畫（`CircularProgressIndicator`、思考中氣泡）時不得用 `pumpAndSettle`**，它會 timeout。改固定次數 `pump()`：
  ```dart
  // 進行中泡泡有一顆永遠在轉的 spinner,pumpAndSettle 會 timeout。
  for (var i = 0; i < 8; i++) { await tester.pump(const Duration(milliseconds: 100)); }
  ```
  現行用例：`test/features/favorites/add_to_trip/add_to_trip_screen_test.dart:117-119`、`test/features/trip_detail/trip_notes_screen_test.dart:1104-1106`。
- 改測試視窗尺寸必須成對還原，兩種寫法擇一，不要混：
  - `tester.view.physicalSize = ...` → 同時設 `tester.view.devicePixelRatio = 1`，並 `addTearDown(tester.view.resetPhysicalSize)` + `addTearDown(tester.view.resetDevicePixelRatio)`（`test/features/shell/app_shell_test.dart:255-258`）。
  - `tester.binding.setSurfaceSize(...)` → `addTearDown(() => tester.binding.setSurfaceSize(null))`（`test/features/trips/trips_list_screen_test.dart:61-64`）。
- **有 size class 分支的畫面，測試必須覆蓋 compact 與 regular 兩種寬度。** 判定規則只有一條：`appIsRegularSizeClass`（`lib/app/adaptive.dart:802-805`，`width >= 720 && height >= 700`）。既有測試的標準尺寸是 compact `Size(390, 844)`、regular `Size(1024, 768)`（`test/features/shell/app_shell_test.dart:255,278`）。`Size(600, 820)` 仍是 compact（寬度未過 720），不要拿它當 regular。

### 新增程式碼的測試門檻

- 新增 model → 至少一個 `fromJson` 測試，且必須含 wire 型別 edge case：nullable 欄位缺漏回 null（`test/models/entry_test.dart:24-32`）、`0`/`1` 轉 bool（`test/models/user_test.dart:24-37`、`test/models/notes_test.dart:138`、`test/models/trip_test.dart:112`）、後端回 int 或 double 都要收（`test/models/entry_test.dart:42-51` rating `4` → `4.0`；`test/models/trip_test.dart:46-54` `memberCount: 3.0` → `3`）。
- 改 `ApiClient` 的四條行為規則（Bearer header／不送 Origin、429 retry、204 空 body、路徑編碼）→ 對應 group 的測試要同步改，不得只改實作。group 命名沿用「規則 N：<行為>」（`test/api/api_client_test.dart:88,113`）。
- 新增 screen → 至少一個 widget test。
- 修 bug → 先寫一支重現該 bug 的失敗測試，再修。

### 格式與 CI 閘門

- **不要跑 `dart format .`** —— 會遞迴進 `build/` 的 Gradle 產物並崩潰。
- 本機格式化指定目錄：`dart format lib test`（視改動加上 `tool`）。
- CI 的格式閘門是 git 追蹤檔清單，不是目錄（`.github/workflows/mobile.yml` 的 `ci` job）：
  ```bash
  git ls-files -z '*.dart' \
    | xargs -0 dart format --output=none --set-exit-if-changed
  ```
- 完成定義：`flutter analyze --no-fatal-infos` 零 error/warning + `flutter test`（跑整個 `test/`）全綠。

> **注意三則常見誤述**（舊文件與早期 `CLAUDE.md`／`AGENTS.md` 都寫過，以本節為準）：
> 1. 「資料 provider 是 `FutureProvider`,override 用 `overrideWith((ref) async => ...)`」—— 實際上 `myTripsProvider`、`tripDetailProvider`、`tripDaysProvider`、`tripNotesProvider` 都已改為 `StreamProvider`，override 必須回 `Stream`。
> 2. 「測試完全不碰 `SecureSessionStore`」—— 該類別已隨 cookie 認證移除（ADR-0014）；現行規則見「測試替身」：不用 `SecureOAuthTokenStore` 的預設平台通道。
> 3. 來源文件都寫「三層鏡像」。實際 `test/` 有 13 個頂層目錄，已補上 `app/`、`ui/`、`flows/`、`platform/`、`docs/` 的擺放規則。

## 測試不可假綠

- **新測試一寫完就綠 = 可疑。** 宣稱一支測試守住某行為之前，先做 mutation check：暫時把實作或斷言期望值改壞 → 跑 → 確認 **FAIL** → 改回 → 確認 PASS。沒紅過的測試不算數。
- 特別容易假綠的兩類：斷言目標其實不在畫面上（`findsNothing` 恆真）、清單／捲動測試的資料量不足以觸發被測條件。既有測試已用註解標明過這個陷阱：「清單必須長到溢出視窗,否則捲不動、最後一張卡停在畫面中段,斷言會假綠燈」（`test/features/trips/trips_list_screen_test.dart:134`）。
- **為既有已出貨的 code 補測試時，流程反過來**：寫測試刻畫既有行為 → 跑 → **預期 PASS**。若預期 PASS 卻 FAIL，停下調查（可能是理解錯，也可能既有 code 真有 bug），**不要改測試去遷就實作**。
- 測試寫完後自然就紅、且紅的原因正是它要抓的東西時，不需要另做 mutation check —— 那已經是真紅燈。例：`test/docs/doc_links_test.dart` 一寫完就抓到 `DESIGN.md` 的兩條懸空連結。
- PR 描述要寫出實際的 `flutter test` 通過數；沒跑起來的測試如實標明環境限制，不得假裝通過。
