import AVFoundation
import Foundation

public enum AudioSessionManager {
    /// Configures AVAudioSession so Thai TTS dubbing plays over PS Remote Play audio
    /// while gently ducking the background game volume instead of pausing it.
    public static func configurePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.mixWithOthers, .duckOthers]
            )
            try session.setActive(true, options: [])
        } catch {
            print("[AudioSessionManager] Failed to configure playback session: \(error.localizedDescription)")
        }
    }

    public static func deactivateIfNeeded() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            print("[AudioSessionManager] Failed to deactivate session: \(error.localizedDescription)")
        }
    }
}
