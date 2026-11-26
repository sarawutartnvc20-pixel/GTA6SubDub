import AVFoundation
import Foundation

public enum ElevenLabsError: Error, LocalizedError {
    case missingAPIKey
    case missingVoiceID
    case invalidURL
    case httpError(Int, String)
    case emptyAudio

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "ยังไม่ได้ตั้งค่า ElevenLabs API Key"
        case .missingVoiceID:
            return "ยังไม่ได้ตั้งค่า ElevenLabs Voice ID"
        case .invalidURL:
            return "URL ของ ElevenLabs API ไม่ถูกต้อง"
        case .httpError(let code, let message):
            return "ElevenLabs API error (\(code)): \(message)"
        case .emptyAudio:
            return "ElevenLabs ไม่ได้ส่งข้อมูลเสียงกลับมา"
        }
    }
}

public final class ElevenLabsClient: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    public static let shared = ElevenLabsClient()

    private let session: URLSession
    private let audioQueue = DispatchQueue(label: "com.gta6subdub.audio-playback")
    private var audioPlayer: AVAudioPlayer?

    private override init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)
        super.init()
    }

    /// Calls ElevenLabs Text-to-Speech API with `eleven_flash_v2_5` for low-latency Thai speech
    /// and returns MP3 audio data ready for AVAudioPlayer.
    public func synthesizeSpeech(
        text: String,
        apiKey: String,
        voiceID: String
    ) async throws -> Data {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw ElevenLabsError.missingAPIKey
        }

        let trimmedVoice = voiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedVoice.isEmpty else {
            throw ElevenLabsError.missingVoiceID
        }

        let urlString = "https://api.elevenlabs.io/v1/text-to-speech/\(trimmedVoice)?output_format=mp3_22050_32"
        guard let url = URL(string: urlString) else {
            throw ElevenLabsError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(trimmedKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")

        let payload: [String: Any] = [
            "text": text,
            "model_id": "eleven_flash_v2_5",
            "voice_settings": [
                "stability": 0.45,
                "similarity_boost": 0.75,
                "style": 0.2,
                "use_speaker_boost": true
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ElevenLabsError.emptyAudio
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw ElevenLabsError.httpError(httpResponse.statusCode, body)
        }

        guard !data.isEmpty else {
            throw ElevenLabsError.emptyAudio
        }

        return data
    }

    /// Plays synthesized MP3 audio immediately over the speaker, mixing/ducking with game audio.
    public func playAudioData(_ data: Data) {
        audioQueue.async { [weak self] in
            guard let self else { return }
            AudioSessionManager.configurePlaybackSession()
            do {
                self.audioPlayer?.stop()
                let player = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.mp3.rawValue)
                player.delegate = self
                player.volume = 1.0
                player.prepareToPlay()
                player.play()
                self.audioPlayer = player
            } catch {
                print("[ElevenLabsClient] Failed to play audio: \(error.localizedDescription)")
            }
        }
    }

    public func stopPlayback() {
        audioQueue.async { [weak self] in
            self?.audioPlayer?.stop()
            self?.audioPlayer = nil
        }
    }
}
