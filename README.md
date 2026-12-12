# StrawTrueAlarm

獨立原生 iOS 鬧鐘 App（Swift／SwiftUI），以 IPA 側載安裝。

**目前狀態：開發中，尚未有可用版本。** 還沒有任何真機驗證，未測項目一律標示為 UNKNOWN 或 NOT_TESTED，不代表已可用。

- Bundle ID：`xyz.wastebase.StrawTrueAlarm`（規劃值，尚未建立 Xcode 專案）
- 響鈴來源：只交給系統（AlarmKit 或本機通知），App 不使用計時器或背景 JavaScript 響鈴
- 只會修改 App 自己建立的鬧鐘，不觸碰使用者既有鬧鐘
- 模擬（Mock）的結果會明確標示，不會當成真實排程

## 文件

- [架構](docs/ARCHITECTURE.md)
- [里程碑與 Gate](docs/MILESTONES.md)

## 開發

```sh
swift test                        # 平台無關核心邏輯（目前 13 項）
scripts/secret-scan.sh            # 工作目錄與完整 git 歷史的敏感資訊掃描
scripts/tests/secret-scan-selftest.sh
```

本專案與既有 StrawAlarm（PWA＋捷徑）無程式碼關係。

## 授權

MIT，見 [LICENSE](LICENSE)。
