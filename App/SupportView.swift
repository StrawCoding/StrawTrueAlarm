#if !APPSTORE
import SwiftUI
import StrawTrueAlarmCore

struct SupportView: View {
    @Environment(\.openURL) private var openURL
    @State private var amount = 60
    @State private var showConfirmation = false
    @State private var linkError = false

    private struct Tier: Identifiable {
        let id: Int
        let title: String
        let detail: String
        let icon: String
    }

    private let tiers = [
        Tier(id: 30, title: "一份小心意", detail: "給開發者一點鼓勵", icon: "heart"),
        Tier(id: 60, title: "請開發者喝咖啡", detail: "支持下一次更新", icon: "cup.and.saucer"),
        Tier(id: 150, title: "支持持續開發", detail: "幫助改善使用體驗", icon: "heart.circle"),
        Tier(id: 300, title: "熱情贊助", detail: "支持專案長期維護", icon: "sparkles")
    ]

    private var links: [String: String] {
        Bundle.main.object(forInfoDictionaryKey: "STADonationLinks") as? [String: String] ?? [:]
    }

    private var selectedURL: URL? {
        SupportConfiguration.destination(for: amount, links: links)
    }

    private var hasPayment: Bool {
        tiers.contains { SupportConfiguration.destination(for: $0.id, links: links) != nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                hero
                if hasPayment {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("選擇贊助金額").font(.headline)
                        ForEach(tiers) { tier in tierCard(tier) }
                        paymentButton
                    }
                } else {
                    unavailable
                }
                community
                Text("贊助完全自願，不會解鎖或限制任何功能。若使用外部付款服務，請以其結帳頁面所顯示的金額、幣別與收款方為準。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(16)
        }
        .background(AlarmTheme.background)
        .navigationTitle("支持開發")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: amount)
        .confirmationDialog("前往外部贊助頁面？", isPresented: $showConfirmation, titleVisibility: .visible) {
            Button("繼續") {
                guard let url = selectedURL else { return }
                openURL(url) { accepted in
                    if !accepted { linkError = true }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("這將離開 App。實際付款由外部服務處理，本 App 不會收集信用卡資料或自動扣款。")
        }
        .alert("無法開啟連結", isPresented: $linkError) {
            Button("確定", role: .cancel) {}
        } message: { Text("請檢查網路或稍後再試。") }
        .onAppear {
            if selectedURL == nil, let first = tiers.first(where: {
                SupportConfiguration.destination(for: $0.id, links: links) != nil
            }) { amount = first.id }
        }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(AlarmTheme.accent.opacity(0.13)).frame(width: 88, height: 88)
                Image(systemName: "heart.fill").font(.system(size: 39, weight: .medium))
                    .foregroundStyle(AlarmTheme.accent)
            }
            Text("讓好用的鬧鐘保持免費")
                .font(.title2.bold()).multilineTextAlignment(.center)
            Text("StrawTrueAlarm 將持續提供免費、無廣告的鬧鐘體驗。喜歡這個專案的話，歡迎支持開發。")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Label("無廣告", systemImage: "checkmark.seal")
                Label("功能不限", systemImage: "checkmark.seal")
            }.font(.caption.weight(.medium)).foregroundStyle(AlarmTheme.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 24))
    }

    private func tierCard(_ tier: Tier) -> some View {
        let enabled = SupportConfiguration.destination(for: tier.id, links: links) != nil
        let active = amount == tier.id && enabled
        return Button {
            amount = tier.id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tier.icon)
                    .font(.title2)
                    .foregroundStyle(AlarmTheme.accent)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(tier.title)).font(.subheadline.weight(.semibold))
                    Text(LocalizedStringKey(enabled ? tier.detail : "尚未開放")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("NT$\(tier.id)").font(.subheadline.weight(.semibold)).monospacedDigit()
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(active ? AlarmTheme.accent : Color.secondary)
            }
            .foregroundStyle(.primary)
            .padding(14)
            .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(active ? AlarmTheme.accent : Color.clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var paymentButton: some View {
        Button {
            showConfirmation = true
        } label: {
            Label("贊助 NT$\(amount)", systemImage: "heart.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(AlarmTheme.accent)
        .foregroundStyle(.black)
        .disabled(selectedURL == nil)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("金錢贊助尚未開放", systemImage: "heart")
                .font(.headline)
            Text("目前可透過 GitHub 給予支持。所有鬧鐘功能仍可免費使用。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private var community: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("免費支持方式").font(.headline)
            Link(destination: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm")!) {
                communityRow("在 GitHub 給星星", detail: "讓更多人認識這個專案", icon: "star")
            }
            Divider()
            Link(destination: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm/issues")!) {
                communityRow("提供建議與回報問題", detail: "幫助改善下一個版本", icon: "bubble.left.and.bubble.right")
            }
            Divider()
            ShareLink(item: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm")!) {
                communityRow("分享給朋友", detail: "讓更多人使用免費鬧鐘", icon: "square.and.arrow.up")
            }
        }
        .padding(16)
        .background(AlarmTheme.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func communityRow(_ title: String, detail: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(AlarmTheme.accent).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(title)).foregroundStyle(.primary).font(.subheadline.weight(.medium))
                Text(LocalizedStringKey(detail)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
#endif
