import Foundation

/// Lightweight `NSFilePresenter` for a `.chiffres` package in iCloud Drive.
/// Registering an active presenter tells macOS / iOS FileProvider (`bird`) that this app
/// is actively using the package so remote changes are prioritized and pushed immediately.
public final class PackageFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    public let presentedItemURL: URL?
    public let presentedItemOperationQueue: OperationQueue

    private let onChange: @Sendable () -> Void
    private let debounceLock = NSLock()
    private var pendingWorkItem: DispatchWorkItem?
    private var isRegistered: Bool = false

    public init(packageURL: URL, onChange: @escaping @Sendable () -> Void) {
        self.presentedItemURL = packageURL
        let queue = OperationQueue()
        queue.name = "ch.minguely.chiffres.package-presenter"
        queue.maxConcurrentOperationCount = 1
        self.presentedItemOperationQueue = queue
        self.onChange = onChange
        super.init()
    }

    deinit {
        stop()
    }

    public func start() {
        debounceLock.lock()
        let shouldRegister = !isRegistered
        isRegistered = true
        debounceLock.unlock()
        if shouldRegister {
            NSFileCoordinator.addFilePresenter(self)
        }
    }

    public func stop() {
        debounceLock.lock()
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        let shouldUnregister = isRegistered
        isRegistered = false
        debounceLock.unlock()
        if shouldUnregister {
            NSFileCoordinator.removeFilePresenter(self)
        }
    }

    public func presentedItemDidChange() {
        scheduleChangeCallback()
    }

    public func presentedSubitemDidAppear(at url: URL) {
        scheduleChangeCallback()
    }

    public func presentedSubitemDidChange(at url: URL) {
        scheduleChangeCallback()
    }

    public func presentedItemDidGain(_ version: NSFileVersion) {
        scheduleChangeCallback()
    }

    private func scheduleChangeCallback() {
        debounceLock.lock()
        pendingWorkItem?.cancel()
        let callback = onChange
        let item = DispatchWorkItem {
            callback()
        }
        pendingWorkItem = item
        debounceLock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4, execute: item)
    }
}
