import AppKit

if CommandLine.arguments.dropFirst().first == "--evaluate-cleanup" {
  Task { @MainActor in
    do {
      try await CleanupEvaluation.run(Array(CommandLine.arguments.dropFirst(2)))
      exit(EXIT_SUCCESS)
    } catch {
      FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
      exit(EXIT_FAILURE)
    }
  }
  RunLoop.main.run()
} else {
  let application = NSApplication.shared
  let delegate = Murmur()
  application.setActivationPolicy(.accessory)
  application.delegate = delegate
  application.run()
}
