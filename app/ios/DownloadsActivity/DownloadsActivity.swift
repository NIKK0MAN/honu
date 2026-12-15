// Downloads in the Dynamic Island and on the lock screen (a Live
// Activity): a sage ring filling as they come, what's coming, and how far.
// Honu starts, updates and ends it (Fetches in Runner/AppDelegate.swift);
// DownloadsAttributes there must stay the same as this one.
import ActivityKit
import SwiftUI
import WidgetKit

struct DownloadsAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// The one coming ("WAIT"), or how many ("3 downloads").
    var title: String
    /// All of them together, 0–1.
    var progress: Double
    /// Still to come; 0 once they're all here.
    var left: Int
  }
}

private let sage = Color(red: 0xB5 / 255, green: 0xC4 / 255, blue: 0x99 / 255)
private let ground = Color(red: 0x19 / 255, green: 0x1B / 255, blue: 0x18 / 255)
private let cream = Color(red: 0xED / 255, green: 0xEB / 255, blue: 0xE3 / 255)

@main
struct DownloadsActivityBundle: WidgetBundle {
  var body: some Widget { DownloadsActivity() }
}

struct DownloadsActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DownloadsAttributes.self) { context in
      // The lock screen's banner.
      HStack(spacing: 14) {
        Ring(progress: context.state.progress, done: context.state.left == 0)
          .frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 2) {
          Text(context.state.left == 0 ? "DOWNLOADED" : "DOWNLOADING")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(cream.opacity(0.6))
          Text(context.state.title)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(cream)
            .lineLimit(1)
        }
        Spacer()
        Text(percent(context.state.progress))
          .font(.system(size: 13, design: .monospaced))
          .foregroundStyle(cream.opacity(0.6))
      }
      .padding(16)
      .activityBackgroundTint(ground)
      .activitySystemActionForegroundColor(cream)
    } dynamicIsland: { context in
      DynamicIsland {
        // Held open: one row on the camera's line, the top strip iOS
        // keeps for it. Ring and words beside it on the left (given the
        // room first), the percentage on the right, all centred up and down.
        DynamicIslandExpandedRegion(.leading, priority: 1) {
          HStack(spacing: 10) {
            Ring(progress: context.state.progress, done: context.state.left == 0)
              .frame(width: 30, height: 30)
            // Beside the camera there's room for one line: the ring says
            // it's downloading, the words say what.
            Text(context.state.title)
              .font(.system(size: 15, weight: .medium))
              .foregroundStyle(cream)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
          }
          .frame(maxHeight: .infinity, alignment: .center)
          .padding(.leading, 6)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(percent(context.state.progress))
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(cream.opacity(0.7))
            .frame(maxHeight: .infinity, alignment: .center)
            .padding(.trailing, 6)
        }
      } compactLeading: {
        // The download icon, as big as the ring opposite it.
        Image(systemName: "arrow.down.circle")
          .resizable()
          .fontWeight(.semibold)
          .foregroundStyle(sage)
          .frame(width: 16, height: 16)
      } compactTrailing: {
        Ring(progress: context.state.progress, done: context.state.left == 0)
          .frame(width: 16, height: 16)
      } minimal: {
        Ring(progress: context.state.progress, done: context.state.left == 0)
          .frame(width: 16, height: 16)
      }
    }
  }
}

private func percent(_ p: Double) -> String { "\(Int((p * 100).rounded()))%" }

/// The app's download mark: a ring filling, then a filled circle with the
/// arrow once everything's here.
struct Ring: View {
  var progress: Double
  var done: Bool

  var body: some View {
    GeometryReader { box in
      let w = box.size.width * 0.12
      ZStack {
        if done {
          Circle().fill(sage)
          Image(systemName: "arrow.down")
            .font(.system(size: box.size.width * 0.5, weight: .bold))
            .foregroundStyle(ground)
        } else {
          Circle().stroke(sage.opacity(0.25), lineWidth: w)
          Circle()
            .trim(from: 0, to: max(0.02, min(1, progress)))
            .stroke(sage, style: StrokeStyle(lineWidth: w, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
      }
      .padding(done ? 0 : w / 2)
    }
  }
}
