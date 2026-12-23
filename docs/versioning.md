# 版號規則

格式是 `主版.次版.修訂`（`x.y.z`），四個 repo 各自獨立編號，不必相同。

| 遞增 | 什麼時候 |
|---|---|
| 主版 `x` | 舊版不能再用，或產品大改版。由擁有者決定 |
| 次版 `y` | 新功能，或使用者明顯感覺得到的改變；修訂歸零 |
| 修訂 `z` | 修正問題、小幅調整 |

- 一版有多項改動時，取最高的一級。
- 版號只增不減，發過的不重用。
- 只改文件或 CI、使用者不受影響時，不遞增版號。
- 功能 PR 不改版號；發版 PR 集中改版號與 `CHANGELOG.md`。只有一個 PR 的版本可以直接在那個 PR 改。
- `CHANGELOG.md` 寫使用者看得懂的變更並附票號。

## 這個 repo

發版時一起改 `VERSION`、`pubspec.yaml`、`CHANGELOG.md`；不一致時正式版的 `tool/production-preflight.sh` 會擋下。

- **Beta 版號**由 `tool/beta-version.sh` 算出：上一個正式版 tag 的修訂號加上之後合併的 PR 數，與 `VERSION` 取較大的。
- **正式版號**必須等於同一個 commit 的 Beta 版號，而且那個 Beta 已上傳成功。Beta 上傳到正式版觸發之間，不合併其他 PR。
- **build 號**由 `tool/next-build-number.rb` 查商店後決定，不手動填；`pubspec.yaml` 的 `+N` 不會用在商店。
- `v<x.y.z>` tag 與 GitHub Release 由 `mobile-production.yml` 建立，不手動建。
- 使用者在帳號頁最下方看得到版號與 build 號，Beta 會多標 `beta`。

細節與理由見 ADR-0021。
