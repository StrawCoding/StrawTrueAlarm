#if os(iOS) && canImport(AlarmKit)
import AlarmKit

/// Shared type used by both the host app and its AlarmKit Live Activity.
@available(iOS 26.1, *)
public struct StrawAlarmMetadata: AlarmMetadata {
    public let label: String
    public init(label: String) { self.label = label }
}
#endif
