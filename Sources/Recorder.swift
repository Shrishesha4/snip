import AVFoundation
import ScreenCaptureKit

/// Records part of a display with the Mac's hardware encoder. Frames go from the screen to the encoder without
/// being copied, and macOS sends one only when something changed, so a still screen costs almost nothing.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    /// The encoder leaves working files next to the recording, so each one gets a folder that is removed afterwards.
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("snip-\(UUID().uuidString)")
    private let queue = DispatchQueue(label: "snip.recorder")
    private var stream: SCStream?
    private var writer: AVAssetWriter!
    private var video: AVAssetWriterInput!
    private var audio: AVAssetWriterInput?
    private var last: CMSampleBuffer?
    private var stopped = false
    /// Called if macOS ends the recording, for example when a display is unplugged.
    var ended: (() -> Void)?

    /// `area` is in points from the display's top left corner.
    func start(display id: CGDirectDisplayID, area: CGRect, codec: Settings.Video, sound: Settings.Sound) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw Failure("That display is gone.") }
        let me = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let scale = CGFloat(filter.pointPixelScale)

        // Whole, even pixels: anything else would be resampled and blur the text.
        func even(_ v: CGFloat) -> Int { max(2, Int((v * scale).rounded(.down)) / 2 * 2) }
        let box = area.intersection(CGRect(x: 0, y: 0, width: display.width, height: display.height))
        guard box.width >= 8, box.height >= 8 else { throw Failure("That area is too small to record.") }
        let (width, height) = (even(box.width), even(box.height))
        let origin = CGPoint(x: (box.minX * scale).rounded() / scale, y: (box.minY * scale).rounded() / scale)

        let c = SCStreamConfiguration()
        c.sourceRect = CGRect(origin: origin, size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale))
        (c.width, c.height) = (width, height)
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        c.colorSpaceName = CGColorSpace.sRGB
        c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        c.queueDepth = 6
        c.showsCursor = true
        c.capturesAudio = sound == .mac
        c.excludesCurrentProcessAudio = true
        c.captureMicrophone = sound == .microphone

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("recording.mp4"), fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        video = AVAssetWriterInput(mediaType: .video, outputSettings: Self.settings(codec, width, height))
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        if sound != .none {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: sound == .mac ? 2 : 1, AVEncoderBitRateKey: sound == .mac ? 128_000 : 80_000])
            a.expectsMediaDataInRealTime = true
            writer.add(a)
            audio = a
        }
        guard writer.startWriting() else { throw writer.error ?? Failure("The video encoder didn't start.") }

        let s = SCStream(filter: filter, configuration: c, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if sound == .mac { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        if sound == .microphone { try s.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }
        do { try await s.startCapture() } catch {
            discard()
            throw error
        }
        stream = s
    }

    private static func settings(_ codec: Settings.Video, _ width: Int, _ height: Int) -> [String: Any] {
        var tuning: [String: Any] = [
            // Screens barely change, so full pictures are rarely needed. Ten seconds keeps seeking quick.
            AVVideoMaxKeyFrameIntervalDurationKey: 10,
            AVVideoMaxKeyFrameIntervalKey: 600,
            AVVideoExpectedSourceFrameRateKey: 60,
            // Smaller for HEVC. For H.264 it would start the video a second in, which some players show as a black gap.
            AVVideoAllowFrameReorderingKey: codec == .hevc,
            // Constant quality: bits are spent only where the picture changes.
            AVVideoQualityKey: codec == .hevc ? 0.55 : 0.6,
        ]
        if codec == .h264 { tuning[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        return [
            AVVideoCodecKey: codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: tuning,
        ]
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !stopped, sample.isValid, writer.status == .writing else { return }
        if type == .screen {
            let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
            guard let raw = info?.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, sample.imageBuffer != nil else { return }
            if last == nil { writer.startSession(atSourceTime: sample.presentationTimeStamp) }
            if video.isReadyForMoreMediaData, video.append(sample) { last = sample }
        } else if last != nil, let audio, audio.isReadyForMoreMediaData {
            audio.append(sample)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.ended?() }
    }

    private func discard() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Finishes the recording, moves it to the screenshots folder and returns where it is.
    func stop() async throws -> URL {
        defer { discard() }
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        try? await stream?.stopCapture()
        stream = nil
        let any = queue.sync { () -> Bool in
            stopped = true
            guard let last else { return false }
            // Nothing arrives while the screen is still, so repeat the last frame to keep the full length.
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 60), presentationTimeStamp: end, decodeTimeStamp: .invalid)
            var copy: CMSampleBuffer?
            if end > last.presentationTimeStamp, CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: last, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr, let copy, video.isReadyForMoreMediaData {
                video.append(copy)
            }
            self.last = nil
            video.markAsFinished()
            audio?.markAsFinished()
            return true
        }
        guard any else { throw Failure("Nothing was recorded.") }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure("The recording couldn't be finished.") }
        let url = try Store.place("Screen Recording", "mp4")
        try FileManager.default.moveItem(at: writer.outputURL, to: url)
        Store.tag(url, "kMDItemIsScreenRecording")
        return url
    }
}
