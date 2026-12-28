# 里程碑與 Gate

> 2026-12-28：以下為早期紀錄。App 已上架，CI 會執行 `swift test` 並編譯；真機項目仍以實測為準。

每個里程碑需要獨立審計 PASS 才能解鎖依賴項。`done` 或測試綠燈本身不代表 PASS。

| 里程碑 | 依賴 | Gate 證據 | 目前狀態 |
|---|---|---|---|
| M0 真機閘門 | — | 免費簽署安裝、AlarmKit 授權、靜音／專注響鈴、鎖屏停止／貪睡、7 天過期行為；App 內證據頁匯出 JSON | NOT_TESTED（暫不取得 iPhone，目前不進行，列為後續任務） |
| M1 核心 | — | `swift test` 全綠（CI macOS）：時區、DST、重複規則、回讀不一致、所有權、失敗傳遞 | Linux 上 Swift 6.1.3 `swift test`：13/13 通過（僅驗證平台無關邏輯）；macOS／iOS SDK 編譯與 CI 尚未執行 |
| M2 引擎 | M1 audit、M0 audit | AlarmKitEngine、NotificationEngine、授權與降級 UI | 程式碼已寫；未編譯；SDK 介面未對照實際 iOS 26 SDK；M0 未做 |
| M3 UI | M2 audit | 列表／編輯、能力偵測頁、VoiceOver 與 Dynamic Type | 程式碼已寫；未編譯；未做 VoiceOver／Dynamic Type 檢查 |
| M4 打包 | M3 audit | CI 產出未簽名 IPA、Release、安裝指南 | 工作流與 `docs/INSTALL.md` 已寫；CI 未執行 |

## 注意事項

- 依使用者指示，目前版本略過測試：未執行 `swift test`，未編譯 iOS App。以上「已寫」皆未驗證。
- AlarmKit 的 API 細節（`AlarmManager.AlarmConfiguration`、`AlarmAttributes`、`requestAuthorization` 回傳型別等）是依文件撰寫，尚未以實際 SDK 對照。首次在 CI 編譯時可能需要修正。
- M0 真機驗證尚未進行。

## M1 尚需完成

- 在 macOS CI（Xcode、iOS 17 SDK）執行 `swift test`，保存原始輸出。
- 獨立審計需自行重跑測試，不採信本文件的狀態。
- Linux 測試使用 Foundation 的 Gregorian 日曆，與 Apple 平台行為可能有細微差異，M1 Gate 以 macOS 結果為準。
