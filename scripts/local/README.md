# 在 Linux 本機建置並上傳 TestFlight

不需要 Mac 或 GitHub macOS runner。GitHub 上的 `release-signed.yml` 仍可作為備援。

## 需要

- xtool 2.0.0-beta.5 以上，並已用 `xtool xcode install` 安裝 Xcode 27.3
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
gh run download <actool-car 的 run id> -n car -D /tmp/sta-car
STA_CAR_DIR=/tmp/sta-car scripts/local/build_appstore.sh 209 1.0.3
python3 scripts/local/upload_testflight.py /tmp/sta-appstore/StrawTrueAlarm-1.0.3-209-appstore.ipa 209
```

建置號必須比已上傳過的大。

## 圖示資源

圖示必須用蘋果的 `actool` 編譯（`.github/workflows/actool-car.yml`）。Linux 的模擬版會讓 TestFlight 顯示預設圖（xtool-org/AssetKit#15）。

## 和 Xcode 建置的差異

- `make_xtool_project.py` 把 `project.yml` 轉成 SwiftPM；新增 target 或相依套件時要同步修改。
- SwiftPM 整包只有一個最低版本，iOS 26.1 的 widget 擴充在副本中以 `if #available` 包起來。
