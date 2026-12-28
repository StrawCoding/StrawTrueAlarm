# StrawTrueAlarm 架構

獨立原生 iOS App（Swift／SwiftUI），以 IPA 側載安裝。與既有 StrawAlarm（PWA＋捷徑）無程式碼關係。

- Bundle ID：`xyz.wastebase.StrawTrueAlarm`（已確認，尚未建立 Xcode 專案）
- 最低支援：iOS 17，iOS 26+ 使用 AlarmKit
- 安裝方式：免費 Apple ID 側載（AltStore／Sideloadly），7 天需重簽

## 核心原則

1. 響鈴只交給系統：AlarmKit（iOS 26+）或本機通知（iOS 17–25）。不使用 `Timer`、背景 JS、Web Push。
2. 裝置宣稱需真機證據；未測項維持 `UNKNOWN` / `NOT_TESTED`。
3. Provenance：每個引擎結果標示 `system` 或 `mock`；UI 對 `mock` 明確標示「模擬」。
4. 所有權：App 自有資料庫記錄的 `systemIDs` 才是可修改的對象；不碰個人既有鬧鐘。
5. 明確狀態：啟用／停用都是顯式寫入後回讀（read-back），不做盲目切換。

## 模組

| 模組 | 狀態 | 說明 |
|---|---|---|
| `StrawTrueAlarmCore`（SwiftPM） | M1 草稿 | 平台無關：`AlarmSpec`、`NextFireCalculator`、`AlarmEngine` 協定、`MockEngine`、`AlarmScheduler` |
| `AlarmKitEngine`（`App/Engines/`） | CI 編譯通過；真機行為須另行驗證 | iOS 26+，`AlarmManager` 排程；以 `#if canImport(AlarmKit)` 保護 |
| `NotificationEngine`（`App/Engines/`） | CI 編譯通過；真機行為須另行驗證 | iOS 17–25 後備，每週重複的 `UNCalendarNotificationTrigger`，每次最多 8 則、間隔 45 秒，全 App 控制在 64 則內；不保證穿透靜音或專注模式 |
| SwiftUI App（`App/`） | CI 編譯通過；真機行為須另行驗證 | 鬧鐘列表與編輯（時間、星期、名稱、啟用）、狀態頁、`AlarmStore`（JSON，Application Support）、`AppModel` |
| Xcode 專案 | `project.yml`（XcodeGen） | 本機不產生 `.xcodeproj`，CI 以 `xcodegen generate` 產生 |

## 重複規則

- 「不選星期」＝每天同一時間（`NextFireCalculator` 每次重算下一個符合的時間）。
- 選了星期＝取最近的選定星期。
- AlarmKit 路徑只排「下一次」的固定時間；每次回到前景或啟動時，`AppModel.reconcile()` 會重新排程，以推進到下一次。鎖屏中長時間未開啟 App 時，後續的重複響鈴**尚未驗證**。

## 調度流程（`AlarmScheduler.apply`）

1. 驗證時間範圍（無效則拋錯，不呼叫引擎）。
2. 取消 `alarm.systemIDs` 中的項目（僅限自有 ID），逐一回讀確認是否仍排程。
3. 若 `isEnabled`：`NextFireCalculator` 算出下一次觸發時間 → `engine.schedule` → 回讀。
4. 回傳 `ApplyOutcome`，`matchesDesired` 由回讀結果決定，而非意圖值。

## 已知未驗證項（全部 UNKNOWN，待 M0 真機）

- 免費 Apple ID 側載是否可使用 AlarmKit 與 Time Sensitive 通知 entitlement。
- 7 天簽署過期後，已排程鬧鐘是否仍會響。
- 靜音／專注模式下 AlarmKit 與通知的實際行為。
- 鎖屏停止／貪睡動作。
- iOS 17–25 通知引擎的連發響鈴在實機上是否可接受。
