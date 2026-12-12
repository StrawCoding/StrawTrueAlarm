# StrawTrueAlarm

獨立原生 iOS 鬧鐘 App（Swift／SwiftUI），以 IPA 側載安裝。

**目前狀態：程式碼已完成（未編譯、未測試、未在 iPhone 上驗證）。** 尚無可用版本；未測項目一律標示為 UNKNOWN 或 NOT_TESTED，不代表已可用。

- Bundle ID：`xyz.wastebase.StrawTrueAlarm`（規劃值，尚未建立 Xcode 專案）
- 響鈴來源：只交給系統（AlarmKit 或本機通知），App 不使用計時器或背景 JavaScript 響鈴
- 只會修改 App 自己建立的鬧鐘，不觸碰使用者既有鬧鐘
- 模擬（Mock）的結果會明確標示，不會當成真實排程

## 文件

- [架構](docs/ARCHITECTURE.md)
- [里程碑與 Gate](docs/MILESTONES.md)
- [安裝（側載 IPA）](docs/INSTALL.md)

## 開發

```sh
brew install xcodegen && xcodegen generate   # 產生 StrawTrueAlarm.xcodeproj（macOS）
scripts/secret-scan.sh                       # 工作目錄與完整 git 歷史的敏感資訊掃描
scripts/tests/secret-scan-selftest.sh
```

CI（`.github/workflows/build-ipa.yml`）會在 macOS 上產生未簽署的 IPA 並上傳為 artifact。

本專案與既有 StrawAlarm（PWA＋捷徑）無程式碼關係。

## 授權

MIT，見 [LICENSE](LICENSE)。
