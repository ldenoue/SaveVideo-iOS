import Foundation
import Observation

@Observable
public final class AppSettings {
    public static let shared = AppSettings()

    private enum Keys {
        static let preferredQuality = "preferredQualityPreset"
        static let autoDetectClipboard = "autoDetectClipboard"
        static let includeAudioOnlyOption = "includeAudioOnlyOption"
    }

    private let defaults: UserDefaults

    public var preferredQuality: QualityPreset {
        didSet {
            defaults.set(preferredQuality.rawValue, forKey: Keys.preferredQuality)
        }
    }

    public var autoDetectClipboard: Bool {
        didSet {
            defaults.set(autoDetectClipboard, forKey: Keys.autoDetectClipboard)
        }
    }

    public var includeAudioOnlyOption: Bool {
        didSet {
            defaults.set(includeAudioOnlyOption, forKey: Keys.includeAudioOnlyOption)
        }
    }

    public init(defaults: UserDefaults = AppGroupConfig.sharedDefaults) {
        self.defaults = defaults
        let rawPreset = defaults.string(forKey: Keys.preferredQuality)
        self.preferredQuality = rawPreset.flatMap(QualityPreset.init(rawValue:)) ?? .best

        if defaults.object(forKey: Keys.autoDetectClipboard) == nil {
            self.autoDetectClipboard = true
        } else {
            self.autoDetectClipboard = defaults.bool(forKey: Keys.autoDetectClipboard)
        }

        if defaults.object(forKey: Keys.includeAudioOnlyOption) == nil {
            self.includeAudioOnlyOption = true
        } else {
            self.includeAudioOnlyOption = defaults.bool(forKey: Keys.includeAudioOnlyOption)
        }
    }
}
