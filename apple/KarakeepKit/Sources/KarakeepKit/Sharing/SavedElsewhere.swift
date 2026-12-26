import Foundation
import notify

/// The Share button's word to the running app that it saved something. It carries nothing, as any program could hear it.
public enum SavedElsewhere {
    private static let name = "com.chetu3319.karakeep.saved"

    public static func post() { notify_post(name) }

    /// One element for each time, or for several together if the app was suspended meanwhile.
    public static func times() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            var token: Int32 = 0
            guard notify_register_dispatch(name, &token, .main, { _ in continuation.yield() }) == NOTIFY_STATUS_OK else {
                return continuation.finish()
            }
            let registered = token
            continuation.onTermination = { _ in notify_cancel(registered) }
        }
    }
}
