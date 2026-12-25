---
status: accepted
---

# 離線佇列 flush 撞 409 STALE_ENTRY 時做三方 rebase,不丟棄離線編輯

停留點與筆記的更新帶 OCC token(`expectedVersion`)。離線期間的編輯進離線佇列,重連後重播;
只要這段時間有協作者改過同一筆,server 的 `version` 已經前進,重播的 PATCH 帶著舊
`expectedVersion` 打回 409 `STALE_ENTRY`。這是整套離線寫入裡唯一會造成資料遺失的缺口 ——
其他離線操作要嘛沒有 version(新增、刪除),要嘛根本是線上限定。

決定:flush 撞到 `STALE_ENTRY` 時,重抓 server 現況、與「離線寫入當下的值」(`base`)做三方比對,
沒有真衝突就換上新 `version` 自動重送,只有「同一個欄位離線與 server 都改了」才停下來問人
(`lib/api/cache/offline_sync_engine.dart` 的 `flushQueue` 與 `_tryRebase`)。為此
`QueuedMutation` 多帶一個 `base`(`lib/api/cache/cache_store.dart:41`),真衝突則寫進一個
獨立且持久化的衝突區(`lib/api/cache/cache_store.dart:154`~`:157`)等使用者二選一。

之所以做得起來,是因為後端 PATCH 是 diff-only:只送有改的欄位。離線沒碰的欄位不送就自然保留
server 的值,所以「合併」實際上退化成「只挑出使用者真的改過的欄位重送」
(`lib/api/cache/rebase_merge.dart` 的 `dirtyFields` + `lib/api/cache/flush_policy.dart` 的
`rebasedBody`),不需要真的把兩個版本組成一份新資料。

## Considered Options

**409 一律上報並丟棄(v1,做過再推翻)** —— 這不是紙上比較的選項,是實際跑過的行為。
`b471bcc`(PR-4 同步引擎)的 `flushQueue` 對任何 `ApiError` 都是 `conflicts.add(m)` +
`removeMutation(m.id)`,註解寫著「v1 不 rebase,列 PR-4b」。`2daa288` 補了一次:5xx 改成保留
佇列,因為「暫時性後端錯誤會永久遺失離線編輯」—— 但 409 仍然照丟。搭配的 UI 是
`dd7efc1` 的紅色狀態列「N 筆變更同步失敗(衝突)」加一顆「知道了」,按下去只是清掉一個記憶體
list。使用者看得到的只有一個數字:哪一筆、改了什麼、原本要改成什麼,全部不存在,而佇列裡那筆
早已被移除。**離線期間的編輯就這樣無聲消失**,而且是在使用者以為「已經存好了」之後。這一條線
被推翻的理由不是設計不夠漂亮,是它真的會吃掉資料。

**重抓 version 後無條件重送(last-write-wins)** —— 只把新的 `version` 換上去、原封不動重送整包,
不做任何比對。實作最短,而且確實不再丟失自己的編輯 —— 代價是改成默默覆蓋協作者的編輯:離線時
只改了標題,重送卻把描述、開始時間一併蓋回離線當下的舊值。以「不遺失資料」為目標的改動,結果
是換一個人的資料被吃掉,不算解決。這條路只保留為降級路徑:`base` 缺失時(舊佇列項升級、或入隊
當下該資源根本沒被快取過)`rebaseMerge` 回空 list(`lib/api/cache/rebase_merge.dart:10`),
退回 last-write-wins —— 有 `base` 才有三方,沒有就只剩兩方,這是資訊不足下的最後手段,不是預設。

**`rebaseMerge` 回傳合併後的結果** —— 直覺上三方 merge 應該吐出一份 merged body,現在它只回
`List<String> conflictFields`(`lib/api/cache/rebase_merge.dart:5`),看起來像個沒寫完的函式,
很容易被後人「順手補完」。**這是刻意的。** 通用 merge 沒有能力決定合併結果:同一次比對裡,
停留點的 `title` 是字串、`startTime` 是時間、筆記的 `fields` 可能是數字,每一種欄位「離線改了、
server 也改了」時該怎麼辦,是欄位語意的問題,不是比對演算法的問題。真正決定重送什麼的是呼叫端
`rebasedBody`(`lib/api/cache/flush_policy.dart`):它知道 body 是 snake_case、知道
`expectedVersion` 要換新值、知道沒被改過的欄位要整個不送好讓 server 的值留著。把這些搬進
`rebaseMerge` 只會讓一個能獨立測的純函式長出 API 形狀的知識。它的職責就是回答「哪些欄位不能
自動決定」,能自動決定的部分由呼叫端依語意處理。

**真衝突留在離線佇列裡等使用者處理** —— 不開衝突區,讓那筆 mutation 待在原地。但佇列的語意是
「插入序 = 重播序」(`lib/api/cache/cache_store.dart:149`),一筆等著人類回答的項目留在裡面,
每次 flush 都會再打一次必定 409 的 PATCH,而且卡住排在它後面的重播。等人的東西和等網路的東西
生命週期不同,混在同一條佇列會逼出一堆「跳過但不移除」的例外規則。分成兩個區之後,主佇列永遠
只裝「可以自動重試的東西」,flush 的迴圈維持單純。

**衝突清單放記憶體(v1 的 `syncConflictsProvider`)** —— v1 把上報的衝突放在記憶體 Notifier 裡。
關掉 app 就沒了,而對應的離線編輯早已離開佇列,等於換一種方式遺失。既然衝突現在是「等使用者回來
處理的待辦」,它的壽命就必須跨重啟,所以真相源改成持久化 store,provider 退化成讀它的
StreamProvider(`lib/features/offline/offline_sync.dart:25`),舊的記憶體版本連同「知道了」一起
移除 —— 兩者並存只會產生兩個互相不同步的衝突數字。

## Consequences

- **離線佇列與衝突區都是裝置上的持久化結構,換掉要做資料遷移。** 快取本身丟了只是重抓一次,
  但這兩個結構裡放的是「使用者已經做了、server 還不知道」的編輯 —— 沒有第二份。sembast → drift
  的搬遷因此只搬佇列與衝突區、不搬回應快取,並在失敗時保留舊檔等下次啟動重試
  (`lib/api/cache/cache_migration.dart:12`)。日後任何一次 schema 變動都要照這個規格處理。
- 舊佇列項沒有 `base` 欄位,讀回來是 `null`,行為降級成 last-write-wins。這是刻意讓升級不崩,
  代價是升級當下還在佇列裡的那幾筆拿不到三方保護。
- 衝突解決有兩顆鈕,但只有一顆會失敗:「保留你的」要重送(可能又離線、又撞 409,
  `lib/api/cache/offline_sync_engine.dart`),「用對方的」純本機移除(同檔)。UI 不能假設兩者對稱 ——
  重送沒成功就不准移除衝突記錄,否則會製造第二次遺失。
- rebase 要重抓的是整包(`/trips/:id/days?all=1` 或 `/trips/:id/notes`),且刻意不寫快取
  (`lib/api/cache/offline_sync_engine.dart`),避免用 server 真相蓋掉同一份快取上其他還沒同步的樂觀 patch。
  重抓在同一輪 flush 內以 cacheKey 去重,同一個行程的多筆衝突只打一次。
- server 回來的 row 沒有 `version` 時不重送,改當衝突上報(`lib/api/cache/offline_sync_engine.dart`)——
  帶著舊 `expectedVersion` 重送會永遠 409,變成 flush 每次都做一樣的事的 livelock。

## 修訂(2026-12-20):衝突區新增「被拒絕」類型,只用於宣告的操作類型

原本只有 `STALE_ENTRY` 會進衝突區;400、非 STALE 的 409,以及 rebase 重抓後發現該筆已被刪除,
都是上報後直接從佇列丟棄。分帳(trip-planner#1827)的離線記帳不能接受這種丟法:一筆支出被
伺服器拒收(金額或分攤值不合法、帳本狀態不允許),或離線修改時別人已刪掉那筆,使用者要能看到
原本記了什麼、為什麼被拒,再決定修正後重送或放棄。

決定:`ConflictRecord` 多帶 `kind`(`stale`/`rejected`)、`errorCode` 與原本的 `method`
(`lib/api/cache/cache_store.dart`)。操作類型以 `OfflineOpSpec.keepWhenRejected` 宣告「被拒絕時
入庫」(`lib/api/cache/offline_op.dart`);宣告的類型在上述情況下存成 `rejected` 衝突,錯誤碼取
伺服器回的 `code`,重抓後找不到該筆時記為 `DATA_NOT_FOUND`
(`lib/api/cache/offline_sync_engine.dart` 的 `_keepRejected`)。未宣告的類型行為不變,所以停留點與
筆記仍照舊丟棄。

「保留我的版本」改依記錄裡的 `method` 重送,不再寫死 `PATCH`:被拒絕的可能是新增(POST)或刪除
(DELETE)。被拒絕的記錄沒有新 `version` 也沒有三方比對結果,重送時原 body 照送;重送若撞
`STALE_ENTRY` 會走原本的 rebase。

只套用在分帳、不套用在停留點與筆記的理由:停留點與筆記的被拒絕情境(例如對方已刪掉那個停留點)
目前沒有可修正的 UI,存進衝突區只會留下一筆使用者無法處理的待辦;把既有行為一併改掉也超出這次
範圍。日後要擴大,只要在該類型的規格加上 `keepWhenRejected`,並讓衝突待處理畫面能呈現它。

舊版存下的衝突記錄沒有 `kind` 與 `method`,讀回來視為 `stale`、`PATCH`,與升級前的行為相同,
不需要資料遷移。

## 修訂(2026-12-20):分帳開啟「被拒絕時入庫」,刪除撞 STALE 另存「刪除與修改衝突」

分帳的九個操作類型(支出、分帳成員、還款各三種)都宣告 `keepWhenRejected`(trip-planner#1856)。
離線刪除送出時若那筆已被別人改過(`409 STALE_ENTRY`),不再只是一筆無法重送的「被拒絕」:回應附上的
`error.current` 存成 `theirs`、其 `version` 存成 `newVersion`,`kind` 記為 `deleteStale`。使用者
選「仍要刪除」時帶 `newVersion` 重送刪除(又被改過就換成最新的衝突、那筆已不存在就視為已刪除);
選保留對方的就只移除衝突。回應沒有 `error.current` 時退回 `rejected`。

`ConflictRecord` 另帶伺服器回的 `error.reason`(例如 `CURRENCY_NOT_ALLOWED`),讓衝突待處理畫面
說明為什麼被拒。舊記錄沒有這兩個欄位,讀回來是 `null`,行為不變。

## 修訂(2026-12-25):同一筆的多次離線修改合成一筆,選擇先進佇列

原本逐筆比對:離線連改同一筆兩次,旅伴也改過時會留下兩筆衝突,選完第一筆後第二筆變成自己和自己
衝突;較舊的衝突選「你的」會蓋掉較新的修改。樂觀快取又自行把 `version` 加一,第二筆修改或刪除
帶著猜出來的版本,可能剛好等於旅伴存好的版本而直接蓋掉(#793)。

決定:

- **版本只用伺服器給的。** 離線修改不改 `version`;前一筆存好後,後面同一筆的操作才接上回應裡的
  新版本。畫面上被自己未送出的修改蓋住的那一列,版本停在修改時看到的那一版,因為旅伴的值被遮住,
  使用者並沒有看過。
- **每個欄位記輸入時間(`entered`)。** 撞到衝突時,同一筆後面的修改與既有的版本衝突合成一筆,
  每欄以最後輸入的為準(`lib/api/cache/conflict_merge.dart`)。某欄存好後,佇列與衝突區裡同欄較舊的
  內容一併移除。
- **選擇先排進佇列再送出。** 離線或中途關閉 App 都不會遺失,取代上面 Consequences「重送沒成功就
  不准移除衝突記錄」與兩顆鈕不對稱的說法。選擇時若紀錄的內容已和畫面上看到的不同,就不套用。
- **刪除帶著待恢復的修改(`editToRestore`,存檔的 key 是 `undone`)。** 改完又刪除而修改撞到衝突時只問要不要刪除;刪除被拒絕或選擇
  保留時,先前的修改重新排入佇列。
- **沒有 `base` 時改為先問。** 上面「Considered Options」與 Consequences 裡的降級 last-write-wins
  不再使用:和雲端不同的欄位一律列為衝突。
- **停留點與筆記的新增與修改也宣告 `keepWhenRejected`。** 衝突待處理畫面已能說明原因並列出內容。
  新增的路徑是共用的,每一筆各留一份紀錄。
- `429` 與 `SYS_*` 視為暫時失敗留在佇列;刪除時那筆已不存在視為成功。
- **暫時失敗只停同一份資料(cacheKey)後面的操作,其他行程照送。** 離線或 401 才整輪停止。重抓最新
  資料失敗時也走同一套分類。
- **403 `PERM_DENIED` 視為被拒絕,不分操作類型都入庫。** 沒有權限重試不會變好,留在佇列只會一直卡住;
  後端的登入問題一律是 401。其他原因不明的 403(例如邊緣攔截)仍視為暫時。
- **寫入衝突與移出佇列在同一個交易裡。** 中途關閉 App 不會留下兩份或都沒有;佇列與衝突區的編號不重複。
- **登出後不寫入前一個帳號的內容。** 快取每次清除就換一個 `generation`;清除前開始的同步、儲存與讀取,
  之後才到的結果一律丟棄。
- **0.55.4 以前排入的操作沒有 `entered`,帶的是猜的版本。** 同一筆有較早的修改、衝突或被拒絕的紀錄時,改用其中
  最小的版本,讓伺服器擋下來再比對。沒有可對照的,分不出來,仍照原版本送出。
- **「修正…」重新比對。** 以紀錄的 `base`、使用者的內容與目前帳本三方比對,沒改的欄位用雲端的;
  同一欄都改過時存檔前先問。

`rebasedBody`、`_tryRebase`、`_keepRejected` 已移除,由 `FieldEdit.toMutation`、`UnsavedEdits.stale`、
`UnsavedEdits.rejected` 取代。`entered`、`undone` 都是 payload 裡的選填欄位,資料庫結構不變;舊資料沒有 `entered` 時以
`createdAt` 排先後。

**`base` 只放看過的雲端內容,不放自己還沒存好的值。** 畫面上被自己的修改蓋住的欄位,改記較早那筆
修改當時的雲端值;那筆也不知道時就不記,等於沒看過,和雲端不同就先問。因此旅伴剛好改成和我先前輸入
相同的值,不會被當成看過。連改同一欄時,旅伴剛好改成我第一次輸入的值也要問。回應遺失時雲端那個值
其實是自己存的,分不出來,所以也會多問一次。

- 前一筆存好後,後面同一筆的 `base` 換成剛存好的值;使用者處理完衝突後,先前畫面上的值也換成看過的
  對方內容。
- 選「你的」時,還在等的較晚修改也改以對方的內容為底,因為使用者已經看過;選「對方的」時不換,
  較晚的修改和雲端不同就再問一次。
- 同一欄位組(支出的金額、幣別、分攤方式與分攤)一起判斷:有版本衝突時另外存好其中一欄,同組較舊的
  輸入一併收尾,不會把舊幣別配上新金額送出。被拒絕的紀錄只收尾同一欄。
- 舊格式的操作在送出或處理衝突前換成目前的格式,其餘程式不必分辨新舊。

停留點與筆記的刪除 API 不收 `expectedVersion`。停留點只能連線時刪除;筆記離線刪除送出時仍會直接刪掉
旅伴改過的內容。連線刪除成功後,那筆的舊衝突與待送修改一併移除。

程式依職責分開(都在 `lib/api/cache/`),入口仍只有 `OfflineSyncEngine`:

- `offline_sync_engine.dart`:送出、重試與同步的順序。
- `offline_queue.dart`:佇列與衝突區的唯一寫入口。鎖、同步輪次與編號都在這裡;要改佇列必須拿到
  `LockedQueue`,而它只在鎖住時給出來。
- `optimistic_cache.dart`:畫面看到的內容,以及修改當下看到的是哪一版。
- `saved_edits.dart`:存好之後,同一筆較舊的內容如何收尾。
- `unsaved_edits.dart`:沒存進去時重送、詢問或跟著刪除保存。
- `conflict_choice.dart`:使用者的選擇換算成要重送的操作(純函式)。
- `conflict_merge.dart`:欄位層級的合併規則(純函式)。
