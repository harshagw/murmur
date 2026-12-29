import AVFoundation
import Foundation

func now() -> Double { ProcessInfo.processInfo.systemUptime }
let args = CommandLine.arguments
let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
guard file.processingFormat.sampleRate == 16000, file.processingFormat.channelCount == 1,
  let buffer = AVAudioPCMBuffer(
    pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
else {
  fatalError("Use mono 16kHz WAV")
}
try file.read(into: buffer)
let samples = buffer.floatChannelData![0]
let duration = Double(buffer.frameLength) / 16000
let decoder = Decoder()
func report(_ phase: String) {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  let cpu =
    Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(
      usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
  print(
    phase,
    String(format: "peak RSS %.1f MiB, CPU time %.3fs", Double(usage.ru_maxrss) / 1_048_576, cpu))
}
report("Baseline")
let start = now()
try decoder.load(
  URL(fileURLWithPath: "Murmur.app/Contents/Resources"), threads: UInt32(args.last!) ?? 1)
print(String(format: "Audio %.2fs, model load %.1fms", duration, 1000 * (now() - start)))
report("Warm")
for i in 0..<5 {
  let tick = now()
  try decoder.begin()
  let ready = now()
  for offset in stride(from: 0, to: Int(buffer.frameLength), by: 1600) {
    _ = try decoder.push(samples + offset, min(1600, Int(buffer.frameLength) - offset))
  }
  let stop = now()
  let result = try decoder.finish()
  let finished = now()
  if i == 0 { print(result) }
  guard !result.isEmpty else { throw Fault("Empty recognition result") }
  print(
    String(
      format: "Session %.1fms • %.1fx realtime • finalize %.1fms", 1000 * (ready - tick),
      duration / (finished - ready), 1000 * (finished - stop)))
}

report("End")
