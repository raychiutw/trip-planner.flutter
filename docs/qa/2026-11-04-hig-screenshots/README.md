# App 截圖

每個 mock 場景在手機與 iPad 上的淺色與深色畫面，用來對照[逐張檢查報告](../2026-11-04-hig-screenshot-review-app.md)與 [`DESIGN.md`](../../../DESIGN.md) §4.3。最近一次全部重拍是 #765，之前各輪的說明與舊圖在 git 歷史。

| 資料夾 | 內容 |
|---|---|
| `light/`、`dark/` | 手機 393×852 pt，縮到寬 603，檔名是場景名稱 |
| `ipad-light/`、`ipad-dark/` | iPad 834×1194 與 1194×834 pt，檔名結尾是寬度 |

檔案與場景一一對應，由 `test/docs/hig_report_totals_test.dart` 守住。

## 怎麼重拍

```sh
flutter test --concurrency=2 test/flows/hig_scene_look*_test.dart \
  --dart-define=HIG_SHOTS=<資料夾> --dart-define=HIG_MODES=淺色,深色
```

再縮到上表的寬度並轉成 128 色 PNG，控制 repo 體積。只拍幾個場景時加 `--dart-define=HIG_SCENES=trips-list,trip-map`。

## 看圖時要知道的

- 這些圖由 `flutter test` 畫出，不是模擬器：全程假資料，不連線。
- 字型以 Noto Sans TC 代替系統字；玻璃是套件的簡化畫法，材質以真機為準，見[實機檢查清單](../2026-12-25-ios27-device-checklist.md)。
- 搜尋欄的字看起來偏低，是代替字型的基線較低；量到的欄位是置中的。
- 沒有狀態列與鍵盤。地圖是純色底，標記與路線不在圖裡。
- 歡迎頁插圖裡的對話文字畫成方塊，是測試環境沒有對應字型，App 裡正常。
