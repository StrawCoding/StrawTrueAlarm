# 在 Linux 本機建置並上傳 TestFlight

不需要 Mac 或 GitHub macOS runner。GitHub 上的 `release-signed.yml` 仍可作為備援。

## 需要

- xtool 2.0.0-beta.5 以上（含 `_emulate actool`），並已用 `xtool xcode install` 安裝 Xcode 27.3
- 對應的 Swift 工具鏈在 `PATH`
- `rcodesign`（apple-codesign 0.29）
- Python 3，含 `cryptography`、`PyYAML`
- ImageMagick 不需要；圖示使用 `design/AppIcon-1024.png`

簽署資料放在 `STA_SIGNING_DIR`（預設 `~/apple-signing`），**絕不放進 repo**：

| 檔案 | 說明 |
|---|---|
| `distribution.key`（可用 `STA_DIST_KEY` 改名） | Apple Distribution 私鑰 |
| `StrawTrueAlarm_AppStore.mobileprovision` | 主 App profile（需含 iCloud） |
| `StrawAlarmActivity_AppStore.mobileprovision` | 擴充元件 profile |
| `AuthKey_<ASC_KEY_ID>.p8`、`asc_issuer_id.txt` | App Store Connect API Key |

## 使用

```sh
export XTOOL=/path/to/xtool RCODESIGN=/path/to/rcodesign ASC_KEY_ID=XXXXXXXXXX
scripts/local/build_appstore.sh 206
python3 scripts/local/upload_testflight.py /tmp/sta-appstore/StrawTrueAlarm-1.0-206-appstore.ipa 206
```

建置號必須比已上傳過的大。

## 和 Xcode 建置的差異

- `make_xtool_project.py` 把 `project.yml` 轉成 SwiftPM；新增 target 或相依套件時要同步修改。
- SwiftPM 整包只有一個最低版本，iOS 26.1 的 widget 擴充在副本中以 `if #available` 包起來。
