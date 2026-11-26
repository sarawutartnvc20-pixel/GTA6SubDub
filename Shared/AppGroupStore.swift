import Foundation

/// Shared configuration and state persisted via App Groups so both the Main App
/// and the ReplayKit Broadcast Upload Extension can read/write settings and subtitles.
public enum AppGroupConfig {
    public static let suiteName = "group.com.gta6subdub.shared"
    public static let mainBundleID = "com.gta6subdub.app"
    public static let broadcastExtensionBundleID = "com.gta6subdub.app.BroadcastUpload"
    public static let darwinNotificationName = "com.gta6subdub.subtitleUpdated" as CFString
}

public final class AppGroupStore: @unchecked Sendable {
    public static let shared = AppGroupStore()

    private enum Keys {
        static let geminiAPIKey = "gemini_api_key"
        static let geminiModel = "gemini_model"
        static let elevenLabsAPIKey = "elevenlabs_api_key"
        static let elevenLabsVoiceID = "elevenlabs_voice_id"
        static let autoDubEnabled = "auto_dub_enabled"
        static let latestEnglishSubtitle = "latest_english_subtitle"
        static let latestThaiSubtitle = "latest_thai_subtitle"
        static let lastUpdatedTimestamp = "last_updated_timestamp"
        static let broadcastStatus = "broadcast_status"
    }

    private let defaults: UserDefaults

    private init() {
        self.defaults = UserDefaults(suiteName: AppGroupConfig.suiteName) ?? .standard
    }

    // MARK: - API Credentials & Options

    public var geminiAPIKey: String {
        get { defaults.string(forKey: Keys.geminiAPIKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.geminiAPIKey) }
    }

    public var geminiModel: String {
        get {
            let value = defaults.string(forKey: Keys.geminiModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? "gemini-2.5-flash" : value
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed.isEmpty ? "gemini-2.5-flash" : trimmed, forKey: Keys.geminiModel)
        }
    }

    public var elevenLabsAPIKey: String {
        get { defaults.string(forKey: Keys.elevenLabsAPIKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.elevenLabsAPIKey) }
    }

    public var elevenLabsVoiceID: String {
        get {
            let value = defaults.string(forKey: Keys.elevenLabsVoiceID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Default public voice ID (Rachel) as fallback placeholder if user hasn't set a custom Thai voice yet.
            return value.isEmpty ? "21m00Tcm4TlvDq8ikWAM" : value
        }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.elevenLabsVoiceID) }
    }

    public var autoDubEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.autoDubEnabled) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.autoDubEnabled)
        }
        set { defaults.set(newValue, forKey: Keys.autoDubEnabled) }
    }

    // MARK: - Live Subtitle State

    public var latestEnglishSubtitle: String {
        get { defaults.string(forKey: Keys.latestEnglishSubtitle) ?? "" }
        set { defaults.set(newValue, forKey: Keys.latestEnglishSubtitle) }
    }

    public var latestThaiSubtitle: String {
        get { defaults.string(forKey: Keys.latestThaiSubtitle) ?? "" }
        set {
            defaults.set(newValue, forKey: Keys.latestThaiSubtitle)
            defaults.set(Date().timeIntervalSince1970, forKey: Keys.lastUpdatedTimestamp)
            postSubtitleUpdatedNotification()
        }
    }

    public var broadcastStatus: String {
        get { defaults.string(forKey: Keys.broadcastStatus) ?? "พร้อมใช้งาน (Ready)" }
        set {
            defaults.set(newValue, forKey: Keys.broadcastStatus)
            postSubtitleUpdatedNotification()
        }
    }

    public var lastUpdatedTimestamp: TimeInterval {
        defaults.double(forKey: Keys.lastUpdatedTimestamp)
    }

    // MARK: - Cross-Process Darwin Notification

    public func postSubtitleUpdatedNotification() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(AppGroupConfig.darwinNotificationName),
            nil,
            nil,
            true
        )
    }

    public func observeSubtitleUpdates(observer: UnsafeRawPointer, callback: @escaping CFNotificationCallback) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            observer,
            callback,
            AppGroupConfig.darwinNotificationName,
            nil,
            .deliverImmediately
        )
    }

    public func removeObserver(_ observer: UnsafeRawPointer) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterRemoveObserver(
            center,
            observer,
            CFNotificationName(AppGroupConfig.darwinNotificationName),
            nil
        )
    }
}
