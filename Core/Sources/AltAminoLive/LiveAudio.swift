import AVFAudio
import Foundation

/// Audio rules shared with the rest of the app while a live session runs.
public enum LiveAudio {
    /// A live session owns the audio session. Voice notes and videos must not change its category
    /// or deactivate it, or the call goes silent.
    @MainActor public internal(set) static var isActive = false

    /// Asks for the microphone if needed. False when the user said no.
    public static func requestMicrophone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }
}

/// Your own audio choices for live sessions, kept between them.
enum LivePreferences {
    private static var defaults: UserDefaults { .standard }
    private static let volumesKey = "live.volumes"
    private static let micVolumeKey = "live.micVolume"

    /// How loud each person plays for you, by uid (1 = as sent). Kept per person, like Discord.
    static var volumes: [String: Double] {
        get { defaults.dictionary(forKey: volumesKey) as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: volumesKey) }
    }

    /// How loud your mic is sent (0...1).
    static var micVolume: Double {
        get { defaults.object(forKey: micVolumeKey) as? Double ?? 1 }
        set { defaults.set(newValue, forKey: micVolumeKey) }
    }
}
