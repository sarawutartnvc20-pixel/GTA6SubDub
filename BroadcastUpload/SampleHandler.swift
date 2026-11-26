import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import ReplayKit
import Vision

final class SampleHandler: RPBroadcastSampleHandler, @unchecked Sendable {
    private let processingQueue = DispatchQueue(label: "com.gta6subdub.ocr-queue", qos: .userInitiated)
    private let minFrameInterval: CFAbsoluteTime = 0.65 // ~1.5 fps to save battery & stay under 50MB extension limit
    private var lastFrameTimestamp: CFAbsoluteTime = 0
    private var isProcessingFrame = false

    private var lastRecognizedText: String = ""
    private var lastAPICallTimestamp: CFAbsoluteTime = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        AudioSessionManager.configurePlaybackSession()
        AppGroupStore.shared.broadcastStatus = "กำลังจับภาพซับไตเติล (Active)"
    }

    override func broadcastPaused() {
        AppGroupStore.shared.broadcastStatus = "หยุดชั่วคราว (Paused)"
    }

    override func broadcastResumed() {
        AudioSessionManager.configurePlaybackSession()
        AppGroupStore.shared.broadcastStatus = "กำลังจับภาพซับไตเติล (Active)"
    }

    override func broadcastFinished() {
        ElevenLabsClient.shared.stopPlayback()
        AppGroupStore.shared.broadcastStatus = "หยุดทำงานแล้ว (Stopped)"
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastFrameTimestamp >= minFrameInterval else { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientation = extractCGImageOrientation(from: sampleBuffer)

        processingQueue.async { [weak self] in
            guard let self else { return }
            guard !self.isProcessingFrame else { return }

            let current = CFAbsoluteTimeGetCurrent()
            guard current - self.lastFrameTimestamp >= self.minFrameInterval else { return }

            self.lastFrameTimestamp = current
            self.isProcessingFrame = true

            self.runOCRAndTranslate(pixelBuffer: pixelBuffer, orientation: orientation)
        }
    }

    private func extractCGImageOrientation(from sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        guard
            let orientationNumber = CMGetAttachment(
                sampleBuffer,
                key: RPVideoSampleOrientationKey as CFString,
                attachmentModeOut: nil
            ) as? NSNumber,
            let orientation = CGImagePropertyOrientation(rawValue: orientationNumber.uint32Value)
        else {
            return .up
        }
        return orientation
    }

    private func runOCRAndTranslate(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        let request = VNRecognizeTextRequest { [weak self] request, error in
            guard let self else { return }

            if let error {
                print("[SampleHandler] Vision OCR error: \(error.localizedDescription)")
                self.isProcessingFrame = false
                return
            }

            let observations = request.results as? [VNRecognizedTextObservation] ?? []
            let rawLines = observations.compactMap { $0.topCandidates(1).first?.string }
            let normalized = self.normalizeSubtitleText(rawLines.joined(separator: " "))

            guard self.shouldProcessNewSubtitle(normalized) else {
                self.isProcessingFrame = false
                return
            }

            self.lastRecognizedText = normalized
            self.lastAPICallTimestamp = CFAbsoluteTimeGetCurrent()

            Task {
                await self.translateAndDub(englishText: normalized)
                self.processingQueue.async {
                    self.isProcessingFrame = false
                }
            }
        }

        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.025
        // Vision coordinates have (0,0) at bottom-left, so y=0, height=0.25 targets the bottom 25% subtitle zone.
        request.regionOfInterest = CGRect(x: 0.05, y: 0.0, width: 0.90, height: 0.25)

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        do {
            try handler.perform([request])
        } catch {
            print("[SampleHandler] VNImageRequestHandler failed: \(error.localizedDescription)")
            isProcessingFrame = false
        }
    }

    private func normalizeSubtitleText(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed
    }

    private func shouldProcessNewSubtitle(_ text: String) -> Bool {
        // Ignore empty or tiny OCR noise (e.g. HUD numbers or icons)
        guard text.count >= 4 else { return false }

        // Avoid re-triggering on identical text
        if text.caseInsensitiveCompare(lastRecognizedText) == .orderedSame {
            return false
        }

        // Avoid rapid re-triggers on minor 1-2 char OCR flicker within 1.2s
        let elapsed = CFAbsoluteTimeGetCurrent() - lastAPICallTimestamp
        if elapsed < 1.2 && isMinorFlicker(old: lastRecognizedText, new: text) {
            return false
        }

        return true
    }

    private func isMinorFlicker(old: String, new: String) -> Bool {
        guard !old.isEmpty else { return false }
        let oldLower = old.lowercased()
        let newLower = new.lowercased()
        if oldLower.contains(newLower) || newLower.contains(oldLower) {
            return abs(oldLower.count - newLower.count) <= 3
        }
        return false
    }

    private func translateAndDub(englishText: String) async {
        let store = AppGroupStore.shared
        store.latestEnglishSubtitle = englishText

        let geminiKey = store.geminiAPIKey
        let geminiModel = store.geminiModel
        guard !geminiKey.isEmpty else {
            store.broadcastStatus = "กรุณาใส่ Gemini API Key ในแอป"
            return
        }

        do {
            let thaiText = try await GeminiClient.shared.translateSubtitle(
                englishText,
                apiKey: geminiKey,
                model: geminiModel
            )
            store.latestThaiSubtitle = thaiText
            store.broadcastStatus = "แปลแล้ว: \(thaiText.prefix(24))..."

            if store.autoDubEnabled {
                let elevenKey = store.elevenLabsAPIKey
                let voiceID = store.elevenLabsVoiceID
                if !elevenKey.isEmpty && !voiceID.isEmpty {
                    let audioData = try await ElevenLabsClient.shared.synthesizeSpeech(
                        text: thaiText,
                        apiKey: elevenKey,
                        voiceID: voiceID
                    )
                    ElevenLabsClient.shared.playAudioData(audioData)
                }
            }
        } catch {
            print("[SampleHandler] Pipeline error: \(error.localizedDescription)")
            store.broadcastStatus = "Error: \(error.localizedDescription)"
        }
    }
}
