# 安裝 StrawTrueAlarm（側載 IPA）

> 狀態：程式碼已完成但未在 iPhone 上驗證。在 M0 真機閘門 PASS 前，所有功能的實際響鈴行為都是 UNKNOWN。

## 取得 IPA

1. 到 GitHub Actions 的 `build-ipa` 工作流，下載最新成功執行的 artifact `StrawTrueAlarm-unsigned-ipa`。
2. 解壓得到 `StrawTrueAlarm-unsigned.ipa`。這是未簽署的檔案，需要用你自己的 Apple ID 簽署。

## 簽署與安裝（免費 Apple ID）

使用 AltStore 或 Sideloadly 其中之一，在你自己的電腦上操作：

1. 安裝 AltStore（需要 AltServer）或 Sideloadly。
2. 用你的 Apple ID 登入，選擇 `StrawTrueAlarm-unsigned.ipa` 進行簽署與安裝。
3. 在 iPhone 的「設定 → 一般 → VPN 與裝置管理」信任該開發者 App。

## 重要限制

- **免費帳號簽署約 7 天會過期**，過期後 App 無法開啟，需要重新簽署。已排程鬧鐘在過期後是否仍會響，**尚未驗證（UNKNOWN）**。
- 免費帳號同時最多 3 個 App ID。
- iOS 26 以上使用 AlarmKit（系統鬧鐘）；iOS 17–25 使用本機通知後備，**不保證穿透靜音與專注模式**。
- 首次開啟時 App 會要求鬧鐘或通知權限，請允許；拒絕時排程會失敗並顯示訊息。

## 不要做的事

- 不要把 Apple ID 密碼提供給任何網站或 App 以外的第三方服務。
- 不要使用來路不明的已簽署 IPA。只使用本專案 CI 產出的未簽署檔案自行簽署。
