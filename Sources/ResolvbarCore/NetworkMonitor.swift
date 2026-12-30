import Foundation
import SystemConfiguration

public final class NetworkMonitor: @unchecked Sendable {
    // Safety invariant: `lock` exclusively guards `store`, and `SCDynamicStoreContext` retains `CallbackBox`
    // via `withExtendedLifetime(box)` during `SCDynamicStoreCreate` so in-flight callbacks on `queue` never UAF.
    private final class CallbackBox: @unchecked Sendable {
        let onChange: @Sendable () -> Void
        init(onChange: @escaping @Sendable () -> Void) {
            self.onChange = onChange
        }
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.resolvbar.network-monitor", qos: .utility)
    private var store: SCDynamicStore?
    private let onChange: @Sendable () -> Void

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard store == nil else { return }

        let box = CallbackBox(onChange: onChange)
        let dynamicStore: SCDynamicStore? = withExtendedLifetime(box) {
            var context = SCDynamicStoreContext(
                version: 0,
                info: Unmanaged.passUnretained(box).toOpaque(),
                retain: { ptr in
                    _ = Unmanaged<CallbackBox>.fromOpaque(ptr).retain()
                    return ptr
                },
                release: { ptr in
                    Unmanaged<CallbackBox>.fromOpaque(ptr).release()
                },
                copyDescription: nil
            )

            let callback: SCDynamicStoreCallBack = { _, _, info in
                guard let info else { return }
                let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
                box.onChange()
            }

            return SCDynamicStoreCreate(
                nil,
                "com.resolvbar.network-monitor" as CFString,
                callback,
                &context
            )
        }

        guard let dynamicStore else { return }

        let keys: [CFString] = [
            "State:/Network/Global/IPv4" as CFString,
            "State:/Network/Global/IPv6" as CFString,
            "Setup:/Network/Global/IPv4" as CFString
        ]
        let patterns: [CFString] = [
            "Setup:/Network/Service/.*/DNS" as CFString,
            "State:/Network/Service/.*/DNS" as CFString,
            "State:/Network/Service/.*/IPv4" as CFString,
            "State:/Network/Service/.*/IPv6" as CFString
        ]

        SCDynamicStoreSetNotificationKeys(dynamicStore, keys as CFArray, patterns as CFArray)
        SCDynamicStoreSetDispatchQueue(dynamicStore, queue)
        self.store = dynamicStore
    }

    public func stop() {
        lock.lock()
        let activeStore = store
        store = nil
        lock.unlock()

        if let activeStore {
            SCDynamicStoreSetDispatchQueue(activeStore, nil)
        }
    }

    deinit {
        stop()
    }
}
