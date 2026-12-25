import AVFoundation
import Cocoa
import FlutterMacOS

/// Plays an imported video wallpaper into a Flutter texture.
///
/// There is one window ground, so there is at most one player: opening a video
/// closes the previous one.
final class WallpaperVideoHost {
  private let channel: FlutterMethodChannel
  private let textures: FlutterTextureRegistry
  private var player: WallpaperVideoPlayer?
  /// Counts requests to open, so that one overtaken while it was still reading
  /// its file does not play.
  private var openings = 0

  init(messenger: FlutterBinaryMessenger, textures: FlutterTextureRegistry) {
    self.textures = textures
    // Must stay in sync with `wallpaperVideoChannelName` in Dart.
    channel = FlutterMethodChannel(
      name: "licoup/wallpaper_video",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "import":
      guard
        let path = arguments["path"] as? String,
        let mediaPath = arguments["mediaPath"] as? String,
        let stillPath = arguments["stillPath"] as? String
      else {
        result(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async { [channel] in
        let samples = WallpaperVideoImporter.run(
          URL(fileURLWithPath: path),
          media: URL(fileURLWithPath: mediaPath),
          still: URL(fileURLWithPath: stillPath)
        ) { percent in
          DispatchQueue.main.async {
            channel.invokeMethod(
              "importProgress", arguments: ["path": path, "percent": percent]
            )
          }
        }
        DispatchQueue.main.async {
          result(samples?.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    case "open":
      close()
      openings += 1
      let opening = openings
      guard let path = arguments["path"] as? String else {
        result(nil)
        return
      }
      // Reading a video's tracks takes several frames' worth of time.
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let source = WallpaperVideoSource(url: URL(fileURLWithPath: path))
        DispatchQueue.main.async {
          guard let self, let source, opening == self.openings else {
            result(nil)
            return
          }
          let opened = WallpaperVideoPlayer(source, textures: self.textures)
          self.player = opened
          result([
            "textureId": opened.textureId,
            "width": source.composition.renderSize.width,
            "height": source.composition.renderSize.height,
          ])
        }
      }
    case "setPlaying":
      if arguments["textureId"] as? Int64 == player?.textureId {
        player?.setPlaying(arguments["playing"] as? Bool ?? false)
      }
      result(nil)
    case "close":
      if arguments["textureId"] as? Int64 == player?.textureId {
        close()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func close() {
    player?.close()
    player = nil
  }
}

private enum WallpaperVideoImporter {
  /// Longest side kept; more would not be visible behind the interface.
  private static let maxSide: CGFloat = 2560
  /// Same cadence as the client's other ambient motion, with room for a clip
  /// that runs a hair over it.
  private static let maxFramesPerSecond: Float = 31

  /// Stores a version of the video at [url] that plays smoothly, a still frame
  /// of it, and returns small JPEG samples spread across it. Nil when the file
  /// has no picture this Mac can decode.
  ///
  /// A phone or screen recording carries several times the pixels and frames a
  /// wallpaper shows, and decoding them all for as long as the window is open
  /// is what makes one stutter.
  static func run(
    _ url: URL, media: URL, still: URL, progress: (Int) -> Void
  ) -> [Data]? {
    let source = AVURLAsset(url: url)
    guard
      source.isPlayable, source.duration.seconds > 0,
      let track = source.tracks(withMediaType: .video).first
    else {
      return nil
    }
    do {
      if isLight(track, of: source) {
        try FileManager.default.copyItem(at: url, to: media)
      } else if try !lighten(track, of: source, into: media, progress: progress) {
        return nil
      }
      let asset = AVURLAsset(url: media)
      let duration = asset.duration.seconds
      guard
        let picture = frame(of: asset, at: min(1, duration / 2), maxSide: 1600),
        let encoded = jpeg(picture)
      else {
        return nil
      }
      try encoded.write(to: still)
      let samples = (0..<8).compactMap { step -> Data? in
        frame(of: asset, at: duration * (Double(step) + 0.5) / 8, maxSide: 96)
          .flatMap(jpeg)
      }
      return samples.isEmpty ? nil : samples
    } catch {
      return nil
    }
  }

  private static func isLight(_ track: AVAssetTrack, of asset: AVAsset) -> Bool {
    max(track.naturalSize.width, track.naturalSize.height) <= maxSide
      && track.nominalFrameRate <= maxFramesPerSecond
      && asset.tracks(withMediaCharacteristic: .containsHDRVideo).isEmpty
  }

  /// Rewrites [track] smaller, in standard range and without sound, keeping
  /// every nth frame at its own time so that the motion stays even.
  private static func lighten(
    _ track: AVAssetTrack, of asset: AVAsset, into media: URL,
    progress: (Int) -> Void
  ) throws -> Bool {
    let scale = min(
      1, maxSide / max(track.naturalSize.width, track.naturalSize.height)
    )
    // Encoders take even sides only.
    let width = Int((track.naturalSize.width * scale / 2).rounded()) * 2
    let height = Int((track.naturalSize.height * scale / 2).rounded()) * 2
    let stride = max(1, Int((track.nominalFrameRate / maxFramesPerSecond).rounded(.up)))

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String:
          kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
          AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
      ]
    )
    output.alwaysCopiesSampleData = false
    reader.add(output)

    let writer = try AVAssetWriter(
      outputURL: media, fileType: media.pathExtension == "mov" ? .mov : .mp4
    )
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
      ]
    )
    input.transform = track.preferredTransform
    writer.add(input)
    let frames = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input, sourcePixelBufferAttributes: nil
    )
    guard reader.startReading(), writer.startWriting() else { return false }
    writer.startSession(atSourceTime: .zero)

    let duration = asset.duration.seconds
    var percent = 0
    var count = 0
    var start = CMTime.zero
    while let sample = output.copyNextSampleBuffer() {
      guard let picture = CMSampleBufferGetImageBuffer(sample) else { continue }
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      if count == 0 { start = time }
      defer { count += 1 }
      let done = min(99, Int((time - start).seconds / duration * 100))
      if done > percent {
        percent = done
        progress(done)
      }
      guard count % stride == 0 else { continue }
      while !input.isReadyForMoreMediaData && writer.status == .writing {
        usleep(500)
      }
      guard frames.append(picture, withPresentationTime: time - start) else {
        break
      }
    }
    input.markAsFinished()
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    finished.wait()
    return reader.status == .completed && writer.status == .completed && count > 0
  }

  private static func frame(
    of asset: AVAsset, at seconds: Double, maxSide: CGFloat
  ) -> CGImage? {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: maxSide, height: maxSide)
    return try? generator.copyCGImage(
      at: CMTime(seconds: seconds, preferredTimescale: 600),
      actualTime: nil
    )
  }

  private static func jpeg(_ image: CGImage) -> Data? {
    NSBitmapImageRep(cgImage: image).representation(
      using: .jpeg,
      properties: [.compressionFactor: 0.85]
    )
  }
}

/// A video read from disk and ready to play.
private struct WallpaperVideoSource {
  let asset: AVAsset
  /// Turns a video that was recorded sideways upright. The frames of a looped
  /// item only reach a video output when it has one.
  let composition: AVVideoComposition

  init?(url: URL) {
    let asset = AVURLAsset(url: url)
    guard asset.isPlayable, !asset.tracks(withMediaType: .video).isEmpty else {
      return nil
    }
    let composition = AVMutableVideoComposition(propertiesOf: asset)
    guard composition.renderSize.width > 0, composition.renderSize.height > 0
    else {
      return nil
    }
    self.asset = asset
    self.composition = composition
  }
}

/// One silent, gapless loop.
private final class WallpaperVideoPlayer: NSObject, FlutterTexture {
  private(set) var textureId: Int64 = 0

  private let textures: FlutterTextureRegistry
  private let player = AVQueuePlayer()
  private let looper: AVPlayerLooper
  private var displayLink: CVDisplayLink?
  /// Written on the main thread and read on Flutter's raster thread.
  private let lock = NSLock()
  private var latest: CVPixelBuffer?

  init(_ source: WallpaperVideoSource, textures: FlutterTextureRegistry) {
    let item = AVPlayerItem(asset: source.asset)
    item.videoComposition = source.composition
    self.textures = textures
    looper = AVPlayerLooper(player: player, templateItem: item)
    super.init()
    // The looper plays copies of the item, and outputs are not copied.
    for loopingItem in looper.loopingPlayerItems {
      loopingItem.add(
        AVPlayerItemVideoOutput(pixelBufferAttributes: [
          kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
          kCVPixelBufferMetalCompatibilityKey as String: true,
          kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
      )
    }
    player.isMuted = true
    player.allowsExternalPlayback = false
    // On by default, and a wallpaper never ends.
    player.preventsDisplaySleepDuringVideoPlayback = false
    textureId = textures.register(self)
  }

  func setPlaying(_ playing: Bool) {
    guard playing != (displayLink != nil) else { return }
    if playing {
      // Frames are asked for by the time the screen will show them. A timer
      // drifts against the refresh and skips one frame, then repeats another.
      CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
      guard let displayLink else { return }
      CVDisplayLinkSetOutputHandler(displayLink) { [weak self] _, _, shown, _, _ in
        let time = shown.pointee
        DispatchQueue.main.async { self?.publishFrame(for: time) }
        return kCVReturnSuccess
      }
      CVDisplayLinkStart(displayLink)
      player.play()
    } else {
      displayLink.map { _ = CVDisplayLinkStop($0) }
      displayLink = nil
      player.pause()
    }
  }

  func close() {
    setPlaying(false)
    looper.disableLooping()
    player.removeAllItems()
    textures.unregisterTexture(textureId)
  }

  private func publishFrame(for shown: CVTimeStamp) {
    guard
      displayLink != nil,
      let output = player.currentItem?.outputs.first as? AVPlayerItemVideoOutput
    else {
      return
    }
    let time = output.itemTime(for: shown)
    guard
      output.hasNewPixelBuffer(forItemTime: time),
      let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    else {
      return
    }
    lock.lock()
    latest = buffer
    lock.unlock()
    textures.textureFrameAvailable(textureId)
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return latest.map(Unmanaged.passRetained)
  }
}
