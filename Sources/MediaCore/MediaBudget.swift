import Dispatch
#if !KATER_IOS15
import Synchronization
#endif

/// Keep normal playback budgets until the OS reports pressure. Change the
/// demuxer budget only at open, so an active decoder never has to restart.
public enum MediaBudget: Sendable {
    case normal, warning, critical

    private final class Monitor: @unchecked Sendable {
        // The source is configured once before activation. Its queue writes
        // only to the synchronized level, never to a player or UI object.
        let level = Mutex(MediaBudget.normal)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical],
            queue: .global(qos: .utility))

        init() {
            source.setEventHandler { [weak self] in
                guard let self else { return }
                let event = source.data
                level.withLock {
                    $0 = event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal
                }
            }
            source.activate()
        }
    }

    private static let monitor = Monitor()
    public static var current: Self { monitor.level.withLock { $0 } }

    private func bytes(_ normal: Int, _ warning: Int, _ critical: Int) -> Int {
        let amount = switch self {
        case .normal: normal
        case .warning: warning
        case .critical: critical
        }
        return amount * 1024 * 1024
    }

    var artworkBytes: Int { bytes(48, 24, 8) }
    public var logoBytes: Int { bytes(12, 6, 2) }
    func relayBytes(extended: Bool) -> Int { extended ? bytes(96, 64, 48) : bytes(48, 32, 24) }

    public func playbackBytes(live: Bool, extended: Bool) -> (ahead: Int, behind: Int) {
        let ahead = live ? bytes(16, 16, 16) : bytes(64, 48, 32)
        let behind = live && extended ? bytes(80, 48, 24) : bytes(12, 8, 4)
        return (ahead, behind)
    }
}
