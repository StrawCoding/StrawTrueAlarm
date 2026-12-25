#if APPSTORE
import SwiftUI
import StoreKit

struct MembershipView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var membership = Membership.shared
    @ObservedObject private var sync = CloudSyncController.shared
    @AppStorage(CloudSyncController.toggleKey) private var syncEnabled = true

    var body: some View {
        List {
            if membership.isMember {
                Section {
                    Label("你是永久會員", systemImage: "checkmark.seal.fill").foregroundStyle(AlarmTheme.accent)
                }
                Section {
                    Toggle("iCloud 同步鬧鐘", isOn: $syncEnabled)
                    Button("立即同步", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await sync.sync(model: model) }
                    }.disabled(!syncEnabled)
                    if let date = sync.lastSync {
                        LabeledContent("上次同步") { Text(date, style: .time) }
                    }
                    if let message = sync.message { Text(message).font(.footnote).foregroundStyle(.orange) }
                } footer: {
                    Text("同步鬧鐘與群組。匯入的鈴聲檔不會同步，其他裝置會改用系統預設鈴聲。")
                }
            } else {
                Section {
                    ForEach(membership.products) { product in
                        Button {
                            Task { await membership.purchase(product) }
                        } label: {
                            HStack {
                                Text(product.displayName).foregroundStyle(.primary)
                                Spacer()
                                Text(product.displayPrice).monospacedDigit()
                            }
                        }.disabled(membership.isBusy)
                    }
                    if membership.products.isEmpty && membership.message == nil { ProgressView() }
                } header: {
                    Text("贊助任一金額即成為永久會員")
                } footer: {
                    Text("一次性購買，不會自動續訂。會員可使用 iCloud 同步鬧鐘；鬧鐘功能本身免費。")
                }
            }
            Section {
                Button("回復購買", systemImage: "arrow.clockwise") { Task { await membership.restore() } }
                    .disabled(membership.isBusy)
                if let message = membership.message { Text(message).font(.footnote).foregroundStyle(.orange) }
                Link("隱私權政策", destination: URL(string: "https://github.com/StrawCoding/StrawTrueAlarm/blob/main/docs/PRIVACY.md")!)
                Link("使用條款", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
            }
        }
        .navigationTitle("會員與 iCloud 同步")
        .navigationBarTitleDisplayMode(.inline)
        .task { await membership.refresh(); await membership.loadProducts() }
        .onChange(of: membership.isMember) { _, member in if member { Task { await sync.sync(model: model) } } }
    }
}
#endif
