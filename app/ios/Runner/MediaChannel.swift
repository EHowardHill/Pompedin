import AVFoundation
import Accelerate
import Flutter
import UIKit

/// `pompedin/media`: share sheet, audio decoding and MP4 encoding for the
/// Dart side (lib/services/platform/native_media.dart). Encoding and
/// decoding run on a serial background queue.
final class MediaChannel {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "com.cinemint.pompedin.media", qos: .userInitiated)
  private var writer: Mp4Writer?  // touched only on `queue`

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "pompedin/media", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func background(_ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?) {
    queue.async {
      do {
        let value = try work()
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "media", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "share":
      share(a, result)
    case "setAppearance":
      let style: UIUserInterfaceStyle =
        switch a["mode"] as? String {
        case "light": .light
        case "dark": .dark
        default: .unspecified
        }
      for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
        scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
      }
      result(nil)
    case "decodeAudio":
      let path = a["path"] as? String ?? ""
      let rate = (a["rate"] as? NSNumber)?.doubleValue ?? 22050
      background(result) {
        let pcm = try AudioDecoder.read(path: path, rate: rate, channels: 1)
        let data = pcm[0].withUnsafeBufferPointer { Data(buffer: $0) }
        return FlutterStandardTypedData(float32: data)
      }
    case "mp4Start":
      background(result) { [self] in
        writer?.cancel()
        writer = nil
        writer = try Mp4Writer(
          path: a["path"] as? String ?? "",
          width: (a["width"] as? NSNumber)?.intValue ?? 0,
          height: (a["height"] as? NSNumber)?.intValue ?? 0,
          fps: max(1, (a["fps"] as? NSNumber)?.intValue ?? 12),
          bitrate: (a["bitrate"] as? NSNumber)?.intValue ?? 8_000_000,
          duration: (a["duration"] as? NSNumber)?.doubleValue ?? 0,
          audioPath: a["audioPath"] as? String,
          volume: Float((a["volume"] as? NSNumber)?.doubleValue ?? 1))
        return nil
      }
    case "mp4Frame":
      let data = (a["rgba"] as? FlutterStandardTypedData)?.data ?? Data()
      background(result) { [self] in
        guard let w = writer else { throw MediaError("No video export is running") }
        try w.append(rgba: data)
        return nil
      }
    case "mp4Finish":
      background(result) { [self] in
        guard let w = writer else { throw MediaError("No video export is running") }
        writer = nil
        try w.finish()
        return nil
      }
    case "mp4Cancel":
      background(result) { [self] in
        writer?.cancel()
        writer = nil
        return nil
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Share sheet

  private func share(_ a: [String: Any], _ result: @escaping FlutterResult) {
    let paths = a["paths"] as? [String] ?? []
    guard !paths.isEmpty, let host = Self.topController() else {
      result(false)
      return
    }
    let vc = UIActivityViewController(
      activityItems: paths.map { URL(fileURLWithPath: $0) }, applicationActivities: nil)
    vc.completionWithItemsHandler = { _, completed, _, _ in result(completed) }
    if let pop = vc.popoverPresentationController {
      pop.sourceView = host.view
      if let x = a["x"] as? Double, let y = a["y"] as? Double,
        let w = a["w"] as? Double, let h = a["h"] as? Double
      {
        pop.sourceRect = CGRect(x: x, y: y, width: w, height: h)
      } else {
        // Under the toolbar's Export button (top right).
        pop.sourceRect = CGRect(x: host.view.bounds.maxX - 120, y: 44, width: 1, height: 1)
        pop.permittedArrowDirections = .up
      }
    }
    host.present(vc, animated: true)
  }

  static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    var vc = window?.rootViewController
    while let presented = vc?.presentedViewController { vc = presented }
    return vc
  }
}

struct MediaError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// MARK: Audio

enum AudioDecoder {
  /// Decodes any Core Audio-readable file to deinterleaved float samples.
  static func read(path: String, rate: Double, channels: AVAudioChannelCount) throws -> [[Float]] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let src = file.processingFormat
    guard
      let dst = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false),
      let converter = AVAudioConverter(from: src, to: dst)
    else { throw MediaError("Unsupported audio format") }

    var out = [[Float]](repeating: [], count: Int(channels))
    let expected = Int(Double(file.length) * rate / src.sampleRate) + 4096
    for i in out.indices { out[i].reserveCapacity(expected) }

    var finished = false
    while true {
      guard let chunk = AVAudioPCMBuffer(pcmFormat: dst, frameCapacity: 16384) else {
        throw MediaError("Out of memory")
      }
      var error: NSError?
      let status = converter.convert(to: chunk, error: &error) { _, outStatus in
        if finished {
          outStatus.pointee = .endOfStream
          return nil
        }
        guard let input = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: 8192),
          (try? file.read(into: input)) != nil, input.frameLength > 0
        else {
          finished = true
          outStatus.pointee = .endOfStream
          return nil
        }
        outStatus.pointee = .haveData
        return input
      }
      if let error { throw error }
      if status == .error { throw MediaError("Audio decoding failed") }
      if let data = chunk.floatChannelData, chunk.frameLength > 0 {
        let n = Int(chunk.frameLength)
        for c in out.indices {
          out[c].append(contentsOf: UnsafeBufferPointer(start: data[c], count: n))
        }
      }
      if status == .endOfStream || (finished && chunk.frameLength == 0) { break }
    }
    return out
  }
}

// MARK: MP4

/// AVAssetWriter wrapper: RGBA frames in, H.264 High (VideoToolbox) plus
/// AAC (AudioToolbox) MP4 out. Audio is fed just ahead of the video so the
/// writer can interleave without stalling.
final class Mp4Writer {
  private let url: URL
  private let writer: AVAssetWriter
  private let video: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let width: Int, height: Int, encWidth: Int, encHeight: Int, fps: Int
  private var frame = 0

  private static let sampleRate = 48_000.0
  private var audioInput: AVAssetWriterInput?
  private var audioFormat: CMAudioFormatDescription?
  private var audio: [[Float]] = []
  private var audioPos = 0

  init(
    path: String, width: Int, height: Int, fps: Int, bitrate: Int, duration: Double,
    audioPath: String?, volume: Float
  ) throws {
    guard width > 0, height > 0 else { throw MediaError("Invalid video size") }
    url = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: url)
    self.width = width
    self.height = height
    self.fps = fps
    encWidth = (width + 1) & ~1
    encHeight = (height + 1) & ~1

    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    video = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: encWidth,
        AVVideoHeightKey: encHeight,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: bitrate,
          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
          AVVideoExpectedSourceFrameRateKey: fps,
          AVVideoMaxKeyFrameIntervalKey: fps * 2,
        ],
      ])
    video.expectsMediaDataInRealTime = false
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: video,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: encWidth,
        kCVPixelBufferHeightKey as String: encHeight,
      ])
    writer.add(video)

    if let audioPath {
      let pcm = try AudioDecoder.read(path: audioPath, rate: Self.sampleRate, channels: 2)
      let limit = Int(duration * Self.sampleRate)
      audio = pcm.map { ch in ch.prefix(limit).map { $0 * volume } }
      if let first = audio.first, !first.isEmpty {
        var asbd = AudioStreamBasicDescription(
          mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
          mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
          mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
          mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        CMAudioFormatDescriptionCreate(
          allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
          magicCookieSize: 0, magicCookie: nil, extensions: nil,
          formatDescriptionOut: &audioFormat)
        let input = AVAssetWriterInput(
          mediaType: .audio,
          outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
          ])
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        audioInput = input
      }
    }

    guard writer.startWriting() else {
      throw writer.error ?? MediaError("Couldn’t start the video writer")
    }
    writer.startSession(atSourceTime: .zero)
  }

  private func wait(_ input: AVAssetWriterInput) throws {
    while !input.isReadyForMoreMediaData {
      if writer.status == .failed { throw writer.error ?? MediaError("Video encoding failed") }
      usleep(1000)
    }
  }

  func append(rgba: Data) throws {
    guard rgba.count >= width * height * 4 else { throw MediaError("Frame data is too short") }
    try wait(video)
    guard let pool = adaptor.pixelBufferPool else {
      throw writer.error ?? MediaError("Video encoder unavailable")
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
    guard let pb = buffer else { throw MediaError("Out of memory") }

    CVPixelBufferLockBaseAddress(pb, [])
    let base = CVPixelBufferGetBaseAddress(pb)!
    let rowBytes = CVPixelBufferGetBytesPerRow(pb)
    memset(base, 0, rowBytes * encHeight)  // black padding for odd sizes
    rgba.withUnsafeBytes { raw in
      var src = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: raw.baseAddress!),
        height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
      var dst = vImage_Buffer(
        data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: rowBytes)
      let rgbaToBgra: [UInt8] = [2, 1, 0, 3]
      vImagePermuteChannels_ARGB8888(&src, &dst, rgbaToBgra, vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(pb, [])

    let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))
    guard adaptor.append(pb, withPresentationTime: time) else {
      throw writer.error ?? MediaError("Video encoding failed")
    }
    frame += 1
    try feedAudio(until: Double(frame) / Double(fps) + 0.25)
  }

  private func feedAudio(until seconds: Double) throws {
    guard let input = audioInput, let format = audioFormat else { return }
    // Clamp in Double first: Int(_:) traps on values it can't represent
    // (finish() passes .greatestFiniteMagnitude).
    let total = audio[0].count
    let end = Int(min(Double(total), max(0, seconds * Self.sampleRate)))
    while audioPos < end {
      try wait(input)
      let n = min(4096, end - audioPos)
      var interleaved = [Float](repeating: 0, count: n * 2)
      for i in 0..<n {
        interleaved[2 * i] = audio[0][audioPos + i]
        interleaved[2 * i + 1] = audio[1][audioPos + i]
      }
      var block: CMBlockBuffer?
      CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: n * 8,
        blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
        dataLength: n * 8, flags: 0, blockBufferOut: &block)
      guard let block else { throw MediaError("Out of memory") }
      interleaved.withUnsafeBytes { bytes in
        _ = CMBlockBufferReplaceDataBytes(
          with: bytes.baseAddress!, blockBuffer: block, offsetIntoDestination: 0,
          dataLength: n * 8)
      }
      var sample: CMSampleBuffer?
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
        sampleCount: n,
        presentationTimeStamp: CMTime(
          value: CMTimeValue(audioPos), timescale: CMTimeScale(Self.sampleRate)),
        packetDescriptions: nil, sampleBufferOut: &sample)
      guard let sample, input.append(sample) else {
        throw writer.error ?? MediaError("Audio encoding failed")
      }
      audioPos += n
    }
  }

  func finish() throws {
    try feedAudio(until: .greatestFiniteMagnitude)
    video.markAsFinished()
    audioInput?.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else {
      try? FileManager.default.removeItem(at: url)
      throw writer.error ?? MediaError("Couldn’t finish the video file")
    }
  }

  func cancel() {
    if writer.status == .writing { writer.cancelWriting() }
    try? FileManager.default.removeItem(at: url)
  }
}
