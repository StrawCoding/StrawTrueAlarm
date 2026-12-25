# StrawTrueAlarm

原生 SwiftUI iOS 鬧鐘，以 IPA 側載安裝。iOS 26.1+ 使用 AlarmKit，較舊版本使用本機通知後備。

## SideStore 安裝與更新

[**SideStore Source JSON**](https://github.com/StrawCoding/StrawTrueAlarm/releases/latest/download/source.json)

複製以下固定來源網址，在 SideStore 的 **Sources → ＋** 新增來源：

```text
https://github.com/StrawCoding/StrawTrueAlarm/releases/latest/download/source.json
```

新增後即可搜尋 StrawTrueAlarm 並安裝，後續正式版本發布時可直接透過 SideStore 更新，無須重新新增來源。

亦可至 [GitHub Releases](https://github.com/StrawCoding/StrawTrueAlarm/releases/latest) 手動下載最新 IPA。新版含稍後提醒所需的 Live Activity Extension，安裝時請保留該擴充元件。

## v0.7.1

- 修正 0.7.0 可能無法以 SideStore 安裝：內建 App 名稱改回英文，桌面名稱仍依系統語言顯示「鬧鐘」。

## v0.7.0

- 匯出與匯入鬧鐘（設定頁）。
- 開啟 App 時確認鬧鐘權限。
- 桌面名稱改為「鬧鐘」（依系統語言）。
- 修正批量略過：系統鬧鐘數量有上限，批量時減少備援數量，被拒絕時自動再減；未略過的鬧鐘會跳出提示。
- App Store 版另有永久會員與 iCloud 同步；本機建置腳本見 `scripts/local/`。

## v0.6.2
- 新增 12 款原創合成鬧鐘音效：晨間鋼琴、水晶風鈴、木琴小徑、微風、星際軌道、聲納、像素街機、節拍器、復古電子鐘、雙鐘鬧鐘、急促警示、三階信標。
- 共 16 款內建音效及 iOS 系統預設；依柔和喚醒、電子節奏、經典鬧鐘、高辨識度警示分類。保留原有鈴聲、自訂音量、試聽、網路及檔案匯入。
- 內建音效為原創 4 秒單聲道 PCM WAV，10–100% 相對音量，每款 10 個資源。CI 驗證 160 個 WAV 的格式、長度、獨特性與音量比例，並檢查實際 IPA 資源。
- 新增五語系名稱及說明。實際聽感、系統響鈴及真機音量仍需測試。

## v0.6.1
- 更新 YouTubeKit 至 0.4.12（2026-12-11），包含上游 JSON Unicode 擷取修正、最新本機 signature solver 相容性改善。
- 保持 `.local` 模式，不啟用遠端解析或轉檔服務。原有本機下載、CAF 轉檔及鬧鐘排程不變。
- 對實際回報失敗的影片仍需真機確認。

## v0.6.0
- YouTube 音訊解析、下載、裁切與 CAF 轉換全部在 iPhone 上執行。不需要自架伺服器、API token 或遠端轉檔服務。
- 使用 [YouTubeKit 0.4.10](https://github.com/alexeichhorn/YouTubeKit)（MIT）且明確只選 `.local`；不使用遠端 fallback。只下載支援的 AAC/M4A 音軌，不下載影片，不額外轉 MP3，直接以 AVFoundation 轉換為 AlarmKit 相容的 CAF。
- YouTube 音訊限 64 MiB、直接音訊限 12 MiB，串流寫入暫存檔，從選定秒數擷取最多 28 秒；成功匯入後刪除暫存檔。
- 匯入需要網路，響鈴不需要網路；只使用具平台與權利人下載授權的內容。解析依賴非官方介面，部分內容或地區可能無法使用，未提供真機成功率保證。
- 移除前版私人轉檔服務及設定欄位。

## v0.5.9（舊版，已由本機方案取代）
- 鬧鐘鈴聲新增「YouTube／網路音訊」，可輸入直接 HTTPS 音訊網址，或以自架的授權音訊轉檔服務取得 YouTube MP3 片段。
- 支援指定起始秒數、命名、下載後裁切並轉為本機 CAF 鈴聲及音量版本；排程不依賴網路。
- YouTube 轉檔需自行部署 私人轉檔服務（已移除），設定 HTTPS API 網址及 token；未提供公共伺服器。僅可處理具有平台及權利人下載授權的內容，不使用登入憑證或繞過存取限制。
- 直接下載限制 12 MiB，片段最多 28 秒；YouTube 伺服器輸出最多 27 秒 MP3。保留原有本機音訊匯入。
- 轉檔服務與真機響鈴尚未完成端對端驗證。

## v0.5.8
- 原生 iOS 國際化：繁體中文（zh-Hant）、簡體中文（zh-Hans）、English（en）、日本語（ja）、한국어（ko）。
- 自動使用 iOS 為 App 選定的語言，不另加 App 內語言選單；其他語言以繁體中文為預設後備。
- 翻譯主介面、群組、星期、鈴聲名稱、贊助、排程錯誤、AlarmKit 權限及 Live Activity。使用者自行輸入的鬧鐘名稱及群組名稱不翻譯。
- CI 檢查五種語系的字串檔及 IPA 內主 App、Widget Extension 資源；實際文字排版、複數格式及各語言真機呈現仍需驗證。

## v0.5.7
- 設定新增「支持 StrawTrueAlarm」，所有現有功能免費、無廣告、無授權檢查。
- 支援自願贊助 NT$30、60、150、300（預選 NT$60），僅在對應的正式收款連結設定後顯示可付款選項。
- 未設定收款時，提供 GitHub Star、問題回報與分享等免費支持方式，不顯示假付款或假成功訊息。
- 維護者可於 `project.yml` 主 App 的 `info.properties.STADonationLinks` 填入各金額對應的 HTTPS 結帳網址。請先確認收款帳戶、幣別、付款金額及服務條款；不應填入 API 金鑰或秘密。
- 目前 SideStore 版採外部自願贊助，尚未接入 StoreKit、付款後端或付費功能鎖。正式上架 App Store 前需另行評估付款規範。

## v0.5.6
- 真正略過下一次：將略過日的星期自原生週期暫時排除，預先註冊該星期接下來四週的固定響鈴，其他星期維持原生無限週期。
- 略過後響鈴停止時由 AlarmKit stopIntent 恢復完整週期，App 前景同步亦可恢復。新排程先建立並回讀，再取消舊排程；容量不足時拒絕略過。
- 保留 5 分鐘稍後提醒。取消略過可立即恢復原週期；略過期間先取消略過才能編輯。混合多選僅略過重複鬧鐘。
- 若系統停止回呼與 App 同步皆未執行，略過星期的固定備援僅涵蓋四週；裝置時間／時區變更、簽署、權限及真機響鈴仍須驗證。

## v0.5.5
- 拆分 SwiftUI 鬧鐘首頁與確認對話框，降低型別推斷複雜度，修正先前 CI 編譯逾時；保留 v0.5.4 稍後提醒功能。

## v0.5.4
- 每筆鬧鐘可選稍後提醒，預設開啟，固定 5 分鐘。AlarmKit 使用 postAlert 300 秒與原生 countdown action；不依賴 App 計時器。
- 新增 AlarmActivity Widget Extension，支援鎖定畫面與動態島倒數；側載時須保留此 extension，可能額外占用 App ID。iOS 17–25 通知後備不提供原生稍後提醒。
- 舊設定預設開啟，僅於系統鬧鐘處於 scheduled 且離響鈴超過 60 秒時遷移既有排程；不主動中斷正在響鈴或倒數的鬧鐘。
- CI 驗證 extension 已打包；真機及 SideStore 簽署仍需驗證。

## v0.5.3
- 可靠性優先：取消需要 App 再次啟動才能恢復的預先略過功能。保留後續排程時僅停止目前正在響鈴的原生週期鬧鐘；尚未響鈴時保留完整原排程。
- 舊版略過記錄於首次同步恢復完整週期，可能重新包含原本略過的日期。正常原生週期不取消、不重排。
- 原生週期由 iOS 管理，不依賴 App 前景啟動；實際響鈴、側載到期和權限狀態仍須真機驗證。

## v0.5.2（已由 v0.5.3 取代）
- 關閉重複鬧鐘時可選擇僅略過下一次、永久關閉或取消，支援首頁、群組和多選。
- 略過以固定系統鬧鐘預先安排後續一次，略過日期過後於 App 同步時恢復原生週期；若不再開啟 App，僅能保證已註冊的那一次排程存在，不能保證無限重複。可從鬧鐘選單取消略過。
- 混合批量選取時，略過只作用於重複鬧鐘，單次鬧鐘不變。

## v0.5.1
- 長按鬧鐘卡片的時間／名稱區域約 0.45 秒，即進入多選模式並選取該筆；首頁與群組內皆適用。
- 短按仍可編輯，選取模式短按切換勾選；長按與短按互斥，開關及選單維持獨立操作。支援選取觸覺回饋及 VoiceOver 選取動作。

## v0.5.0
- 群組整合在鬧鐘首頁，點擊資料夾查看單獨群組頁面；群組內外支援多選、移動、新建群組、批量啟停。
- 群組移動與重新命名僅更新本機分類，不重排原有鬧鐘。
- 支援從檔案匯入合法取得的鈴聲（29 秒內），轉為 CAF 並建立獨立相對音量版本。不讀取或散布 Apple 私有系統音檔。
- SideStore 更新來源：`https://github.com/StrawCoding/StrawTrueAlarm/releases/latest/download/source.json`（首次成功公開 Release 後可用）。CI 依已編譯 IPA 的實際版本與大小生成來源並發布。
- 免費簽署限制仍適用；SideStore 真機更新與匯入鈴聲響鈴需驗證。

## v0.4.1
- 新增 Ember Clock 原創 App Icon：深石墨底、暖橘色鬧鐘與簡潔指針。
- 可編輯向量原稿：[`design/AppIcon.svg`](design/AppIcon.svg)。本機先安裝 `brew install xcodegen imagemagick`，執行 `python3 scripts/generate-tones.py` 與 `bash scripts/generate-app-icon.sh`，再執行 `xcodegen generate`。
- CI 產生 1024×1024 無透明度的圖示，並驗證 AppIcon 已編入資源及 Info.plist。

## v0.4.0
- 單次鬧鐘可於排程結束後在下次同步自動刪除；保留的鬧鐘停用，再次開啟自動選擇今天或明天同一時間。
- 精簡首頁、群組、設定，移除快速新增及常態技術診斷資訊；仍保留實際錯誤提示。
- 內建鈴聲提供 10–100% 相對音量，預設沿用 iOS 音量。使用預製 PCM 振幅，不修改 iOS 系統音量；系統預設鈴聲不支援獨立音量。
- 真機音量及響鈴行為仍需驗證。

## v0.3.0
- 每筆鬧鐘可選系統預設或四款原創內建鈴聲，支援試聽。
- 群組建立、分類、批量啟用與停用，逐筆驗證與失敗摘要；移除群組不刪除鬧鐘。
- 本機開發先執行 `python3 scripts/generate-tones.py` 再執行 `xcodegen generate`；CI 驗證四個 WAV 均已打包。
- 實際 AlarmKit 自訂鈴聲仍需真機測試。

## v0.2.0
- 深色／淺色／系統外觀；下一次已回讀鬧鐘及倒數總覽。
- 單次指定日期、每天、平日、週末、自訂星期。
- 快速新增、搜尋、排序、啟停、編輯、複製、確認刪除。
- 逐筆系統回讀、手動同步、錯誤提示、設定入口。
- 舊版資料相容；保留已存在的原生重複鬧鐘。
- 系統回讀只證明排程存在，不代表實際響鈴已驗證。

## 安裝
建議使用上方 [SideStore 更新來源](#sidestore-安裝與更新)，或在 [GitHub Releases](https://github.com/StrawCoding/StrawTrueAlarm/releases/latest) 下載最新正式 IPA，以自己的 Apple ID 簽署安裝。開發測試版可從 [GitHub Actions](https://github.com/StrawCoding/StrawTrueAlarm/actions) 下載成功的 build-ipa artifact。維持原 Bundle ID：xyz.wastebase.StrawTrueAlarm。

## 驗證
CI 執行 swift test 並編譯 ARM64 unsigned IPA。真機、LiveContainer、過期簽名、重新開機、鎖屏／專注模式及響鈴測試須分別驗證。保留 iOS 原生時鐘作關鍵鬧鐘備援。
