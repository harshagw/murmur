// Murmur's type, palette and motion. Keep the ink warm in both appearances.
import SwiftUI

enum Studio {
  static let paper = Color(red: 0.989, green: 0.986, blue: 0.976)
  static let graphite = Color(red: 0.105, green: 0.105, blue: 0.101)
  static let cream = Color(red: 1, green: 0.974, blue: 0.902)
  static let live = Color(red: 1, green: 0.565, blue: 0.40)
  static let liveInk = Color(red: 0.7, green: 0.21, blue: 0.1)
  static let title = Font.system(size: 23, weight: .semibold)
  static let brand = Font.system(size: 16, weight: .bold, design: .rounded)
  static let label = Font.system(size: 13, weight: .semibold)
  static let text = Font.system(size: 15, weight: .regular)
  static let meta = Font.system(size: 12)
  static let key = Font.system(size: 11, weight: .medium, design: .rounded)
  static let inset: CGFloat = 28
  static let meter = NSColor(srgbRed: 1, green: 0.61, blue: 0.46, alpha: 1)
  static let capsule = NSColor(srgbRed: 0.07, green: 0.07, blue: 0.067, alpha: 0.98)
  static let ease = Animation.easeOut(duration: 0.14)
}

// The same asymmetric five-stroke mark becomes a live meter in the button.
// Limit updates to this view. It doesn't run a timer or invalidate history.
final class Signal: ObservableObject {
  @Published var levels = [CGFloat](repeating: 0, count: 5)
  func update(_ volume: Float) { levels = Array(levels.dropFirst()) + [CGFloat(volume)] }
  func rest() { levels = [CGFloat](repeating: 0, count: 5) }
}

struct VoiceMark: View {
  @ObservedObject var signal: Signal
  let live: Bool
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    let levels = signal.levels
    HStack(spacing: 2.1) {
      ForEach(0..<5, id: \.self) { index in
        Capsule().frame(width: 2.7, height: 20)
          .scaleEffect(
            x: 1,
            y: live && !reduced ? 0.2 + levels[index] * 0.8 : [0.39, 0.85, 0.56, 1, 0.44][index])
      }
    }.animation(reduced ? nil : .easeOut(duration: 0.095), value: levels).accessibilityHidden(true)
  }
}

struct Press: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.96 : 1)
      .opacity(configuration.isPressed ? 0.74 : 1)
      .animation(reduced ? nil : Studio.ease, value: configuration.isPressed)
  }
}

@MainActor
enum AppIcons {
  private static let images: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 32
    return cache
  }()
  static func icon(_ name: String) -> NSImage? {
    if let image = images.object(forKey: name as NSString) { return image }
    let workspace = NSWorkspace.shared
    guard !name.contains("/"), !name.isEmpty else { return nil }
    let filename = name + ".app"
    let directories = [
      "/Applications", "/System/Applications", "/System/Applications/Utilities",
      NSHomeDirectory() + "/Applications",
    ]
    let match = directories.map { $0 + "/" + filename }.first {
      FileManager.default.fileExists(atPath: $0)
    }
    let running = workspace.runningApplications.first { $0.localizedName == name }
    guard let url = running?.bundleURL?.path ?? match else { return nil }
    let icon = workspace.icon(forFile: url)
    icon.size = NSSize(width: 32, height: 32)
    images.setObject(icon, forKey: name as NSString)
    return icon
  }
}
