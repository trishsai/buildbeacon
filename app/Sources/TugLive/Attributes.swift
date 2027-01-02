// ActivityKit came to macOS with the macOS 27.3 SDK. Older toolchains build the app without Live Activities.
#if os(macOS) && compiler(>=6.4) && canImport(ActivityKit, _version: 313)
import ActivityKit
import TugCore

/// One Live Activity stands for everything Sleevetug has to say.
@available(macOS 27.3, *)
public struct TugAttributes: ActivityAttributes {
    public typealias ContentState = Brief
    public init() {}
}
#endif
