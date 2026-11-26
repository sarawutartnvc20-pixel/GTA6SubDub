import AVFoundation
import AVKit
import Combine
import CoreMedia
import CoreVideo
import SwiftUI
import UIKit

@MainActor
public final class PiPSubtitleManager: NSObject, ObservableObject {
    @Published public private(set) var isPiPActive = false
    @Published public private(set) var isPiPSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published public private(set) var currentThaiText: String = "รอซับไตเติลจากเกม..."
    @Published public private(set) var currentEnglishText: String = ""
    @Published public private(set) var broadcastStatus: String = "พร้อมใช้งาน (Ready)"

    public let displayLayer: AVSampleBufferDisplayLayer = {
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        return layer
    }()

    private var pipController: AVPictureInPictureController?
    private var pollTimer: Timer?
    private var keepAliveTimer: Timer?
    private var lastRenderedText: String = ""
    private var frameIndex: Int64 = 0

    public override init() {
        super.init()
        setupPiPController()
        startObservingAppGroup()
        renderSubtitleFrame(thaiText: currentThaiText)
    }

    deinit {
        pollTimer?.invalidate()
        keepAliveTimer?.invalidate()
        AppGroupStore.shared.removeObserver(Unmanaged.passUnretained(self).toOpaque())
    }

    private func setupPiPController() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPSupported = false
            return
        }

        AudioSessionManager.configurePlaybackSession()

        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.pipController = controller
    }

    public func togglePiP() {
        guard let pipController else { return }
        AudioSessionManager.configurePlaybackSession()

        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else {
            renderSubtitleFrame(thaiText: currentThaiText)
            pipController.startPictureInPicture()
        }
    }

    // MARK: - App Group Observation

    private func startObservingAppGroup() {
        let observerPtr = Unmanaged.passUnretained(self).toOpaque()
        AppGroupStore.shared.observeSubtitleUpdates(observer: observerPtr) { _, observer, _, _, _ in
            guard let observer else { return }
            let manager = Unmanaged<PiPSubtitleManager>.fromOpaque(observer).takeUnretainedValue()
            Task { @MainActor in
                manager.refreshFromAppGroup()
            }
        }

        // Lightweight fallback timer in case Darwin notification is coalesced while backgrounded.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshFromAppGroup()
            }
        }

        // Keep-alive frame enqueue so AVSampleBufferDisplayLayer stays active in PiP.
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPiPActive else { return }
                self.renderSubtitleFrame(thaiText: self.currentThaiText)
            }
        }
    }

    public func refreshFromAppGroup() {
        let store = AppGroupStore.shared
        let latestThai = store.latestThaiSubtitle
        let latestEng = store.latestEnglishSubtitle
        let status = store.broadcastStatus

        if broadcastStatus != status {
            broadcastStatus = status
        }
        if currentEnglishText != latestEng {
            currentEnglishText = latestEng
        }
        if !latestThai.isEmpty && latestThai != currentThaiText {
            currentThaiText = latestThai
            renderSubtitleFrame(thaiText: latestThai)
        }
    }

    // MARK: - Render Subtitle to CVPixelBuffer -> CMSampleBuffer

    private func renderSubtitleFrame(thaiText: String) {
        let width = 960
        let height = 240
        let size = CGSize(width: width, height: height)

        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1.0
        rendererFormat.opaque = true

        let image = UIGraphicsImageRenderer(size: size, format: rendererFormat).image { ctx in
            // Dark background for high contrast over PS Remote Play
            UIColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = .center
            paragraphStyle.lineBreakMode = .byWordWrapping
            paragraphStyle.lineSpacing = 6

            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = CGSize(width: 0, height: 2)

            let fontSize: CGFloat = thaiText.count > 75 ? 32 : (thaiText.count > 45 ? 38 : 44)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: UIColor(red: 1.0, green: 0.92, blue: 0.35, alpha: 1.0),
                .paragraphStyle: paragraphStyle,
                .shadow: shadow
            ]

            let attributedText = NSAttributedString(string: thaiText, attributes: attributes)
            let insetRect = CGRect(x: 32, y: 20, width: width - 64, height: height - 40)
            let textSize = attributedText.boundingRect(
                with: insetRect.size,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            let drawRect = CGRect(
                x: insetRect.minX,
                y: insetRect.minY + max(0, (insetRect.height - textSize.height) / 2.0),
                width: insetRect.width,
                height: min(insetRect.height, textSize.height + 8)
            )
            attributedText.draw(in: drawRect)
        }

        guard let cgImage = image.cgImage,
              let pixelBuffer = makePixelBuffer(from: cgImage, width: width, height: height),
              let sampleBuffer = makeSampleBuffer(from: pixelBuffer)
        else {
            return
        }

        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayLayer.enqueue(sampleBuffer)
        lastRenderedText = thaiText
    }

    private func makePixelBuffer(from cgImage: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
            return nil
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDescription else {
            return nil
        }

        frameIndex += 1
        let now = CMTime(value: frameIndex, timescale: 30)
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: now,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else {
            return nil
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sampleBuffer
    }
}

extension PiPSubtitleManager: AVPictureInPictureControllerDelegate {
    nonisolated public func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
        }
    }

    nonisolated public func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
        }
    }

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        print("[PiPSubtitleManager] Failed to start PiP: \(error.localizedDescription)")
        Task { @MainActor in
            self.isPiPActive = false
        }
    }
}

extension PiPSubtitleManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {}

    nonisolated public func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    nonisolated public func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated public func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

public struct PiPHostLayerView: UIViewRepresentable {
    public let displayLayer: AVSampleBufferDisplayLayer

    public init(displayLayer: AVSampleBufferDisplayLayer) {
        self.displayLayer = displayLayer
    }

    public func makeUIView(context: Context) -> LayerContainerView {
        let view = LayerContainerView()
        view.hostedLayer = displayLayer
        view.layer.addSublayer(displayLayer)
        return view
    }

    public func updateUIView(_ uiView: LayerContainerView, context: Context) {
        uiView.setNeedsLayout()
    }

    public final class LayerContainerView: UIView {
        weak var hostedLayer: AVSampleBufferDisplayLayer?

        public override func layoutSubviews() {
            super.layoutSubviews()
            hostedLayer?.frame = bounds
        }
    }
}
