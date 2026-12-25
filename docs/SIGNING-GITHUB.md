# GitHub Actions 簽署與 TestFlight 上傳設定

> 狀態：workflow 已寫好（`.github/workflows/release-signed.yml`），**尚未在 GitHub 上實際執行過**。在第一次成功 archive 之前，所有簽署步驟都是未驗證的。

憑證與私鑰只放在 GitHub repo 的 **Settings → Secrets and variables → Actions**，不寫入 repo、不貼到聊天。

## 需要設定的 Secrets

| 名稱 | 內容 | 取得方式 |
|---|---|---|
| `APPLE_TEAM_ID` | 10 碼 Team ID | Apple Developer 後台 → Membership |
| `DIST_CERT_P12_BASE64` | Apple Distribution 憑證（含私鑰）的 `.p12`，做 base64 | 在 Mac 的「鑰匙圈」匯出 `.p12`，再 `base64 -i dist.p12 \| pbcopy` |
| `DIST_CERT_PASSWORD` | 匯出 `.p12` 時設定的密碼 | 自己設定 |
| `PROVISIONING_PROFILE_BASE64` | App Store 發佈用 provisioning profile，做 base64 | 開發者後台 → Profiles → 建立 App Store profile（綁 `xyz.wastebase.StrawTrueAlarm` 與上面的憑證），下載 `.mobileprovision` |
| `PROVISIONING_PROFILE_NAME` | 該 profile 的名稱（不是檔名） | 同上 |
| `EXT_PROVISIONING_PROFILE_BASE64` | `xyz.wastebase.StrawTrueAlarm.AlarmActivity` 擴充的 App Store profile，做 base64 | 同上，另建一份 |
| `EXT_PROVISIONING_PROFILE_NAME` | 該 profile 的名稱 | 同上 |
| `ASC_KEY_ID` | App Store Connect API Key 的 Key ID | App Store Connect → 使用者與存取 → 整合 → App Store Connect API |
| `ASC_ISSUER_ID` | Issuer ID | 同上頁面 |
| `ASC_KEY_P8_BASE64` | `AuthKey_<KeyID>.p8` 做 base64 | `.p8` 只能下載一次，請妥善保存 |

## 執行方式

1. GitHub → Actions → `release-signed` → Run workflow。
2. 預設只做 archive 並產出 `StrawTrueAlarm-signed.ipa`（artifact，保留 14 天）。**不會上傳。**
3. 只有勾選 `upload_testflight` 才會用 `altool` 上傳到 App Store Connect。上傳後會出現在 TestFlight，屬於對外可見的動作。

## 注意

- 建置號 `CFBundleVersion` 在 CI 改寫為 `100 + github.run_number`，每次執行都會遞增，TestFlight 才不會拒絕重複版本。
- `project.yml` 仍保持 `CODE_SIGNING_ALLOWED: NO`，簽署參數只在 CI 指令列覆寫，本機與 `build-ipa` 不受影響。
- 側載用的未簽署 IPA（`build-ipa`）不變。
- 按照 `docs/MILESTONES.md`，M0 真機閘門尚未 PASS。用 TestFlight 測試前，請先理解響鈴行為仍是 UNKNOWN。
