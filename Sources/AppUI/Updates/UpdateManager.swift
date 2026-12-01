import Combine
import Foundation
import Sparkle

@MainActor
public final class UpdateManager: NSObject, ObservableObject {
    public enum State: Equatable {
        case notConfigured
        case idle
        case checking
        case updateAvailable
        case upToDate
        case noCompatibleUpdate
        case failed
    }

    @Published public private(set) var state: State
    @Published public private(set) var canCheckForUpdates = false
    @Published public private(set) var automaticChecksEnabled = false
    /// Sparkle's persisted date of the most recent check attempt.
    @Published public private(set) var lastUpdateCheckDate: Date?
    /// The date of the last appcast validated in this process.
    @Published public private(set) var lastSuccessfulCheck: Date?

    private let bundle: Bundle
    private let configuration: UpdateConfiguration?
    private var updater: SPUUpdater?
    private var observations: [NSKeyValueObservation] = []
    private var didStart = false

    public init(bundle: Bundle = .main) {
        let configuration = UpdateConfiguration(infoDictionary: bundle.infoDictionary ?? [:])
        self.bundle = bundle
        self.configuration = configuration
        state = configuration == nil ? .notConfigured : .idle
        super.init()
    }

    public func start() {
        guard !didStart, configuration != nil else { return }
        didStart = true

        let driver = SPUStandardUserDriver(hostBundle: bundle, delegate: nil)
        let updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: driver, delegate: self)
        do {
            try updater.start()
        } catch {
            state = .failed
            return
        }

        self.updater = updater
        automaticChecksEnabled = updater.automaticallyChecksForUpdates
        canCheckForUpdates = updater.canCheckForUpdates
        lastUpdateCheckDate = updater.lastUpdateCheckDate
        observations.append(updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, let updater = self.updater else { return }
                self.canCheckForUpdates = updater.canCheckForUpdates
            }
        })
        observations.append(updater.observe(\.lastUpdateCheckDate) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, let updater = self.updater else { return }
                self.lastUpdateCheckDate = updater.lastUpdateCheckDate
            }
        })
    }

    public func checkForUpdates() {
        guard let updater, updater.canCheckForUpdates else { return }
        updater.checkForUpdates()
    }

    public func setAutomaticChecksEnabled(_ isEnabled: Bool) {
        guard let updater, isEnabled != updater.automaticallyChecksForUpdates else { return }
        updater.automaticallyChecksForUpdates = isEnabled
        automaticChecksEnabled = updater.automaticallyChecksForUpdates
    }
}

extension UpdateManager: SPUUpdaterDelegate {
    public func feedURLString(for updater: SPUUpdater) -> String? {
        configuration?.feedURLString
    }

    public func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        state = .checking
    }

    public func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        if appcast.signingValidationStatus == .succeeded {
            lastSuccessfulCheck = Date()
        }
    }

    public func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        guard item.signingValidationStatus == .succeeded else {
            state = .failed
            return
        }
        state = .updateAvailable
    }

    public func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let userInfo = (error as NSError).userInfo
        if let item = userInfo[SPULatestAppcastItemFoundKey] as? SUAppcastItem,
           item.signingValidationStatus != .succeeded {
            state = .failed
            return
        }
        let reason = userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
        switch reason.flatMap({ SPUNoUpdateFoundReason(rawValue: $0.int32Value) }) {
        case .onLatestVersion, .onNewerThanLatestVersion:
            state = userInfo[SPULatestAppcastItemFoundKey] is SUAppcastItem ? .upToDate : .noCompatibleUpdate
        default:
            state = .noCompatibleUpdate
        }
    }

    public func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard let error = error as NSError? else {
            if state == .checking { state = .idle }
            return
        }
        if error.domain == SUSparkleErrorDomain {
            switch SUError(rawValue: Int32(exactly: error.code) ?? 0) {
            case .noUpdateError, .installationCanceledError, .installationAuthorizeLaterError:
                if state == .checking { state = .idle }
                return
            default:
                break
            }
        }
        state = .failed
    }
}
