import ComposableArchitecture
import SwiftUI

// MARK: - KnobbyHUDView

struct KnobbyHUDView: View {
  let store: StoreOf<KnobbyHUD>
  let onToggle: () -> Void
  let onOpenSettings: () -> Void
  let onQuit: () -> Void

  @Namespace private var focusNamespace

  var body: some View {
    VStack(spacing: 0) {
      ZStack(alignment: .topTrailing) {
        HStack(alignment: .top, spacing: 10) {
          if !store.audioMetrics.isEmpty {
            columnView(metrics: store.audioMetrics)
          }

          if !store.audioMetrics.isEmpty && !store.displayMetrics.isEmpty {
            Rectangle()
              .fill(Color.white.opacity(0.12))
              .frame(width: 1)
              .padding(.vertical, 6)
          }

          if !store.displayMetrics.isEmpty {
            columnView(metrics: store.displayMetrics)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 44)
        .padding(.horizontal, 10)
        .padding(.bottom, 14)

        Menu {
          Button("Toggle \(appName)", action: onToggle)
          Divider()
          Button("Settings…", action: onOpenSettings)
          Divider()
          Button("Quit \(appName)", action: onQuit)
        } label: {
          Image(systemName: "ellipsis")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.55))
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.top, 12)
        .padding(.trailing, 14)
        .accessibilityLabel("Menu")
      }
      .background(
        UnevenRoundedRectangle(
          topLeadingRadius: 0,
          bottomLeadingRadius: 24,
          bottomTrailingRadius: 24,
          topTrailingRadius: 0,
          style: .continuous,
        )
        .fill(Color.black)
      )
      .animation(.spring(duration: 0.22, bounce: 0.15), value: store.focusedKind)
      .environment(\.colorScheme, .dark)

      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private func columnView(metrics: [AdjustableMetric]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(metrics) { metric in
        MetricRowView(
          metric: metric,
          isFocused: metric.id == (store.focusedKind ?? store.metrics.first?.id),
          focusNamespace: focusNamespace,
          onSelect: { store.send(.rowTapped(metric.id)) },
          onMuteTap: { store.send(.muteButtonTapped(metric.id)) },
          onValueChange: { store.send(.sliderChanged(metric.id, $0)) },
          onDragChange: { store.send(.sliderDragChanged($0)) },
        )
      }
    }
    .frame(width: .knobbyWidth - 20)
  }
}

// MARK: - MetricRowView

private struct MetricRowView: View {
  let metric: AdjustableMetric
  let isFocused: Bool
  let focusNamespace: Namespace.ID
  let onSelect: () -> Void
  let onMuteTap: () -> Void
  let onValueChange: (Float) -> Void
  let onDragChange: (Bool) -> Void

  private var isAudio: Bool {
    if case .outputDevice = metric.kind { return true }
    return false
  }

  private var isMuted: Bool {
    isAudio && metric.isMuted
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(metric.deviceName)
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(Color.white.opacity(isFocused ? 0.95 : 0.62))
          .lineLimit(1)
          .truncationMode(.tail)

        Spacer(minLength: 4)

        Text(metric.formattedValue)
          .font(.system(size: 11, weight: .medium).monospacedDigit())
          .foregroundStyle(Color.white.opacity(isMuted ? 0.35 : (isFocused ? 0.72 : 0.45)))
          .contentTransition(.numericText())
      }

      HStack(spacing: 10) {
        Button {
          if isAudio {
            onMuteTap()
          } else {
            onSelect()
          }
        } label: {
          Image(systemName: metric.imageName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white.opacity(isMuted ? 0.35 : (isFocused ? 0.95 : 0.7)))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.imageAccessibilityDescription)

        IslandSlider(
          value: metric.currentValue,
          isMuted: isMuted,
          label: metric.deviceName,
          formattedValue: metric.formattedValue,
          onChange: onValueChange,
          onDragChange: onDragChange,
        )
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 8)
    .background {
      if isFocused {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(Color.white.opacity(0.10))
          .matchedGeometryEffect(id: "focusedRow", in: focusNamespace)
      }
    }
    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .onTapGesture(perform: onSelect)
  }
}

// MARK: - IslandSlider

private struct IslandSlider: View {
  let value: Float
  let isMuted: Bool
  let label: String
  let formattedValue: String
  let onChange: (Float) -> Void
  let onDragChange: (Bool) -> Void

  @State private var isDragging = false

  private let trackHeight: CGFloat = 5
  private let thumbSize: CGFloat = 15

  var body: some View {
    GeometryReader { proxy in
      let width = max(proxy.size.width, thumbSize)
      let clamped = CGFloat(max(0, min(1, value)))
      let usableWidth = width - thumbSize
      let thumbX = usableWidth * clamped
      let fillWidth = thumbX + thumbSize / 2

      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.white.opacity(0.18))
          .frame(height: trackHeight)

        Capsule()
          .fill(isMuted ? Color.white.opacity(0.22) : Color.white)
          .frame(width: max(trackHeight, fillWidth), height: trackHeight)

        Circle()
          .fill(Color.white)
          .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
          .frame(width: thumbSize, height: thumbSize)
          .offset(x: thumbX)
      }
      .frame(height: max(thumbSize, 20))
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { gesture in
            if !isDragging {
              isDragging = true
              onDragChange(true)
            }
            let ratio = Float((gesture.location.x - thumbSize / 2) / max(usableWidth, 1))
            onChange(max(0, min(1, ratio)))
          }
          .onEnded { _ in
            isDragging = false
            onDragChange(false)
          }
      )
    }
    .frame(height: 20)
    .accessibilityElement()
    .accessibilityLabel(label)
    .accessibilityValue(formattedValue)
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment:
        onChange(min(1, value + 0.1))
      case .decrement:
        onChange(max(0, value - 0.1))
      @unknown default:
        break
      }
    }
  }
}

// MARK: - Previews

#Preview("2 Audio, 2 Displays") {
  KnobbyHUDView(
    store: Store(
      initialState: KnobbyHUD.State(
        focusedKind: .outputDevice(1),
        metrics: [
          AdjustableMetric(kind: .outputDevice(1), deviceName: "Studio Display Speakers", currentValue: 0.65),
          AdjustableMetric(kind: .outputDevice(2), deviceName: "MacBook Pro Speakers", currentValue: 0.25, isMuted: true),
          AdjustableMetric(kind: .displayDevice(10), deviceName: "Studio Display", currentValue: 0.55),
          AdjustableMetric(kind: .displayDevice(20), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ],
      )
    ) {
      KnobbyHUD()
    },
    onToggle: {},
    onOpenSettings: {},
    onQuit: {},
  )
  .frame(width: 640, height: 240)
}

#Preview("Asymmetric (3 Audio, 1 Display)") {
  KnobbyHUDView(
    store: Store(
      initialState: KnobbyHUD.State(
        focusedKind: .outputDevice(1),
        metrics: [
          AdjustableMetric(kind: .outputDevice(1), deviceName: "AirPods Pro", currentValue: 0.72),
          AdjustableMetric(kind: .outputDevice(2), deviceName: "Studio Display Speakers", currentValue: 0.45),
          AdjustableMetric(kind: .outputDevice(3), deviceName: "MacBook Pro Speakers", currentValue: 0.15, isMuted: true),
          AdjustableMetric(kind: .displayDevice(10), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ],
      )
    ) {
      KnobbyHUD()
    },
    onToggle: {},
    onOpenSettings: {},
    onQuit: {},
  )
  .frame(width: 640, height: 300)
}
