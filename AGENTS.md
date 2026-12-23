# Tripline App

## Matt Pocock skill 工作流

新增、移除或改變產品行為，或修改 production code，一律走這個流程：

`/grill-with-docs → /to-spec → /to-tickets → /implement → /code-review`

1. **釐清 `/grill-with-docs`**：能從 repo 查到的自己查。定案的詞彙寫進 `GLOSSARY.md`；難以逆轉、缺脈絡會困惑、有真實取捨三者都成立才開 ADR。
2. **規格 `/to-spec`**：預設不可省略。提出最少、最高層的既有測試 seam，經使用者確認後發到 GitHub Issues，標 `ready-for-agent`。
3. **拆票 `/to-tickets`**：拆成可獨立驗證的垂直切片，標明 blocking，經使用者同意後發布。
4. **實作 `/implement`**：不可省略，也不得以直接手動編輯取代。內部以 `/tdd` 一次一個紅綠切片。
5. **審查 `/code-review`**：`/implement` 的完成 gate。從固定的比較點審查，Standards 與 Spec 分開列。

- **小功能例外**：單一 context 做得完、沒有 blocker、沒有需要另行發布的產品決策，也沒有有意義的垂直切片時，`/grill-with-docs` 確認範圍與測試 seam 後可直接 `/implement`。
- 步驟 1–3 在同一個 context 完成，不中途 compact；接近上限用 `/handoff`。每個 `/implement` 用新的 context。
- 寫 `lib/` 的程式碼前先讀 `CODING_STANDARDS.md` 相關的節，它是 `/code-review` Standards 軸的依據。UI／UX 另讀 `DESIGN.md`。
- 完成定義：`flutter analyze` 零 error／warning，`flutter test` 全綠。
- 不直接 commit 到 `master`，開 feature branch 後以 PR 合併。
- 純唯讀回答、狀態查核，以及只維護 agent 指令本身，不需要走這個流程。

### 其他入口

| 情境 | 用 |
|---|---|
| Bug | `/diagnosing-bugs`，先找出 root cause 與重現方式 |
| 外部進來的 issue | `/triage`；`/to-tickets` 產的票不用再 triage |
| 需要跑起來才能回答的設計問題 | `/prototype` |
| 大到一個 session 裝不下 | `/wayfinder` |
| 不確定用哪個 | `/ask-matt` |

### 哪些 skill 可以自主呼叫

- **只能由擁有者輸入 `/name`**：`ask-matt`、`grill-with-docs`、`grill-me`、`to-spec`、`to-tickets`、`implement`、`implement-spec`、`triage`、`wayfinder`、`improve-codebase-architecture`、`handoff`、`retro`、`setup-matt-pocock-skills`、`teach`。
- **agent 可自主呼叫**：`tdd`、`code-review`、`diagnosing-bugs`、`domain-modeling`、`codebase-design`、`prototype`、`research`、`grilling`、`pr`、`wizard`、`writing-for-agents`。
- 沒出現在 session 的 skill 清單不代表沒安裝。Codex 裝在 `~/.agents/skills/`，Claude Code 裝在 `~/.claude/plugins/cache/`。

### 設定

- **Issue tracker**：GitHub Issues（`raychiutw/trip-planner.flutter`），用 `gh` 操作。見 `docs/agents/issue-tracker.md`。
- **Triage labels**：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。見 `docs/agents/triage-labels.md`。
- **Domain docs**：single-context，根目錄 `GLOSSARY.md` 與 `docs/adr/`。見 `docs/agents/domain.md`。

## 版號規則

格式是 `主版.次版.修訂`（`x.y.z`）。Tripline 四個 repo（Web、API、App、Agent）各自獨立編號，不必相同。

| 遞增 | 什麼時候 |
|---|---|
| 主版 `x` | 舊版不能再用，或產品大改版。由擁有者決定 |
| 次版 `y` | 新功能，或使用者明顯感覺得到的改變；修訂歸零 |
| 修訂 `z` | 修正問題、小幅調整 |

- 一版有多項改動時，取最高的一級。
- 版號只增不減，發過的不重用。
- 只改文件或 CI、使用者不受影響時，不遞增版號。
- 功能 PR 不改版號；發版 PR 集中改版號與 CHANGELOG。只有一個 PR 的版本可以直接在那個 PR 改。
- `CHANGELOG.md` 寫使用者看得懂的變更並附票號。
- 發版要改的檔案與 Beta／正式版號的關係：`docs/versioning.md`。改規則時兩邊一起改。
