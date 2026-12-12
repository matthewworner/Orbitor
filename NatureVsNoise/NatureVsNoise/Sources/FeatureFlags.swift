import Foundation

struct FeatureFlags {
    /// Backing defaults store. Defaults to `.standard` for Foundation-only unit tests;
    /// bound to `ScreenSaverDefaults(forModuleWithName:)` at runtime by `SettingsController`
    /// and `NatureVsNoiseView` so System Settings and `legacyScreenSaver` share preferences.
    static var defaults: UserDefaults = .standard

    // User defaults keys
    private static let showLabelsKey = "showLabels"
    private static let maxSatelliteCountKey = "maxSatelliteCount"
    private static let enableStarfieldKey = "enableStarfield"
    private static let enableToySatsKey = "enableToySats"
    private static let showTrailsKey = "showTrails"
    private static let enableAudioKey = "enableAudio"

    // Default values for safe preset
    static let safePreset: [String: Any] = [
        showLabelsKey: false,
        maxSatelliteCountKey: 50,
        enableStarfieldKey: true,
        enableToySatsKey: true,
        showTrailsKey: true,
        enableAudioKey: false
    ]
    
    // Full preset with all features enabled
    static let fullPreset: [String: Any] = [
        showLabelsKey: true,
        maxSatelliteCountKey: 5000,
        enableStarfieldKey: true,
        enableToySatsKey: true,
        showTrailsKey: true,
        enableAudioKey: true
    ]

    // Getters with defaults
    static var showLabels: Bool {
        get { defaults.bool(forKey: showLabelsKey) }
        set { defaults.set(newValue, forKey: showLabelsKey); defaults.synchronize() }
    }

    static var maxSatelliteCount: Int {
        get { defaults.integer(forKey: maxSatelliteCountKey) }
        set { defaults.set(newValue, forKey: maxSatelliteCountKey); defaults.synchronize() }
    }

    static var enableStarfield: Bool {
        get { defaults.bool(forKey: enableStarfieldKey) }
        set { defaults.set(newValue, forKey: enableStarfieldKey); defaults.synchronize() }
    }

    static var enableToySats: Bool {
        get { defaults.bool(forKey: enableToySatsKey) }
        set { defaults.set(newValue, forKey: enableToySatsKey); defaults.synchronize() }
    }

    static var showTrails: Bool {
        get { defaults.bool(forKey: showTrailsKey) }
        set { defaults.set(newValue, forKey: showTrailsKey); defaults.synchronize() }
    }
    
    static var enableAudio: Bool {
        get { defaults.bool(forKey: enableAudioKey) }
        set { defaults.set(newValue, forKey: enableAudioKey); defaults.synchronize() }
    }

    // Initialize with safe defaults if not set
    static func initializeDefaults() {
        for (key, value) in safePreset {
            if defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.synchronize()
    }

    // Reset to safe preset
    static func resetToSafePreset() {
        for (key, value) in safePreset {
            defaults.set(value, forKey: key)
        }
        defaults.synchronize()
    }
    
    // Apply full preset
    static func applyFullPreset() {
        for (key, value) in fullPreset {
            defaults.set(value, forKey: key)
        }
        defaults.synchronize()
    }
}