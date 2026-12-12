import SwiftUI
import StrawTrueAlarmCore

/// Group contents use the same editing and multi-selection experience as the main alarm page.
struct AlarmGroupsView: View {
    let name: String
    var body: some View { AlarmCollectionView(group: name) }
}
