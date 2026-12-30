import AVFoundation
import Accelerate

struct Fault: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// Owned by the decode queue. Only the quantized model survives between utterances.
final class Decoder {
  private var model: OpaquePointer?
  private var session: OpaquePointer?
  private var transcript = Transcript()
  var previewEnabled = true
  func load(_ folder: URL, threads: UInt32 = 1) throws {
    if model != nil { return }
    var error = [CChar](repeating: 0, count: 512)
    model = tinyasr_load_file(
      folder.appendingPathComponent("english.tzf").path,
      folder.appendingPathComponent("silero_vad.onnx").path, &error, 512)
    guard let model else { throw Fault("Model load failed. " + String(cString: error)) }
    tinyasr_set_threads(model, threads)
  }
  func begin(beam: Int = 4, threads: Int? = nil, title: String = "", nearby: String = "",
    hints: String = "") throws {
    guard let model else { throw Fault("Model unavailable") }
    var error = [CChar](repeating: 0, count: 512)
    if let threads { tinyasr_set_threads(model, UInt32(max(1, threads))) }
    session = tinyasr_session_new(model, "en", nil, UInt32(min(16, max(1, beam))), 1, &error, 512)
    guard session != nil else { throw Fault("English unavailable. " + String(cString: error)) }
    if !title.isEmpty || !nearby.isEmpty || !hints.isEmpty {
      tinyasr_session_set_context(session, title, nearby, hints, 0)
    }
  }
  private func read(_ json: UnsafePointer<CChar>?) throws {
    guard let json else { throw Fault("Recognition interrupted") }
    if json[0] == 91 && json[1] == 93 { return }
    try transcript.accept(
      Data(
        bytesNoCopy: UnsafeMutableRawPointer(mutating: json), count: strlen(json),
        deallocator: .none), preview: previewEnabled)
  }
  func push(_ pcm: UnsafePointer<Float>, _ count: Int) throws -> String {
    try read(tinyasr_session_push(session, pcm, count))
    return previewEnabled ? transcript.preview : ""
  }
  func finish() throws -> String {
    defer { discard() }
    try read(tinyasr_session_finish(session))
    return transcript.final.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  func discard() {
    if let session { tinyasr_session_free(session) }
    session = nil
    transcript = Transcript()
  }
  deinit {
    discard()
    if let model { tinyasr_free(model) }
  }
}

// A fixed pool bounds pending audio. Never run recognition or wait for the decoder on the input thread.
final class Capture {
  lazy var engine = AVAudioEngine()
  private let lock = NSLock()
  private var pool: [AVAudioPCMBuffer] = []
  private var open = true
  private var tapped = false
  private var failed = false
  private let queue: DispatchQueue
  private let decoder: Decoder
  private var converter: AVAudioConverter!
  private var output: AVAudioPCMBuffer!
  var update: ((String, Float) -> Void)?
  var failure: ((Error) -> Void)?
  init(_ queue: DispatchQueue, _ decoder: Decoder) {
    self.queue = queue
    self.decoder = decoder
  }
  func start() throws {
    let node = engine.inputNode
    let format = node.outputFormat(forBus: 0)
    try prepare(format)
    node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate * 0.06), format: nil)
    { [weak self] audio, _ in
      self?.enqueue(audio)
    }
    tapped = true
    engine.prepare()
    try engine.start()
  }
  func prepare(_ format: AVAudioFormat) throws {
    guard format.channelCount > 0, format.sampleRate >= 8000,
      format.commonFormat == .pcmFormatFloat32,
      let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
      let resampler = AVAudioConverter(from: format, to: mono)
    else { throw Fault("No compatible microphone") }
    converter = resampler
    converter.sampleRateConverterQuality = AVAudioQuality.medium.rawValue
    let capacity = AVAudioFrameCount(max(8192, format.sampleRate * 0.25))
    output = AVAudioPCMBuffer(
      pcmFormat: mono,
      frameCapacity: AVAudioFrameCount(ceil(Double(capacity) * 16000 / format.sampleRate)) + 512)
    for _ in 0..<8 { pool.append(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!) }
  }
  func enqueue(_ input: AVAudioPCMBuffer) {
    lock.lock()
    defer { lock.unlock() }
    guard open else { return }
    guard let buffer = pool.popLast(), input.frameLength <= buffer.frameCapacity,
      input.format == buffer.format
    else {
      open = false
      queue.async { self.fail(Fault("Microphone changed or audio overloaded")) }
      return
    }
    buffer.frameLength = input.frameLength
    for (src, dst) in zip(
      UnsafeMutableAudioBufferListPointer(input.mutableAudioBufferList),
      UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList))
    {
      memcpy(dst.mData!, src.mData!, Int(src.mDataByteSize))
    }
    queue.async {
      defer {
        self.lock.lock()
        self.pool.append(buffer)
        self.lock.unlock()
      }
      guard !self.failed else { return }
      do { try self.convert(buffer) } catch { self.fail(error) }
    }
  }
  private func fail(_ error: Error) {
    failed = true
    DispatchQueue.main.async { self.failure?(error) }
  }
  private func convert(_ buffer: AVAudioPCMBuffer?) throws {
    var available = buffer
    var error: NSError?
    output.frameLength = 0
    let status = converter.convert(to: output, error: &error) { _, state in
      guard let chunk = available else {
        state.pointee = buffer == nil ? .endOfStream : .noDataNow
        return nil
      }
      available = nil
      state.pointee = .haveData
      return chunk
    }
    if let error { throw error }
    guard status != .error else { throw Fault("Audio conversion failed") }
    let n = Int(output.frameLength)
    guard n > 0 else { return }
    let p = output.floatChannelData![0]
    let preview = try decoder.push(p, n)
    var rms: Float = 0
    vDSP_rmsqv(p, 1, &rms, vDSP_Length(n))
    let level = min(1, sqrt(rms * 7))
    DispatchQueue.main.async { self.update?(preview, level) }
  }
  func detach() {
    lock.lock()
    open = false
    lock.unlock()
    if tapped {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
      tapped = false
    }
  }

  func stop(cancel: Bool, completion: @escaping (Result<String, Error>) -> Void) {
    lock.lock()
    open = false
    lock.unlock()
    // All accepted buffers are queued. Decode the tail during hardware teardown.
    // Completion returns to the main queue after stop() has returned.
    queue.async {
      let result = Result<String, Error> {
        defer { self.decoder.discard() }
        if cancel { return "" }
        guard !self.failed else { throw Fault("Audio capture interrupted") }
        if self.converter != nil { try self.convert(nil) }
        return try self.decoder.finish()
      }
      DispatchQueue.main.async { completion(result) }
    }
    detach()
  }
}
