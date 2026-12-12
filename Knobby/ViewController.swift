import AppKit
import Carbon
import Foundation
import Observation

// MARK: - ViewController

final class ViewController: NSViewController {

  // MARK: Lifecycle

  init(model: Model, onDismiss: @escaping () -> Void = {}) {
    self.onDismiss = onDismiss
    self.model = model
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  isolated deinit {
    observationTask?.cancel()
    firstResponderObservation?.invalidate()
  }

  // MARK: Internal

  var firstSlider: NSSlider? {
    guard let kind = visibleMetricKinds.first else { return nil }
    return rowsByKind[kind]?.slider
  }

  override func loadView() {
    view = NSView()
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    container.addSubview(columnsStack)
    container.addSubview(menuButton)
    view.addSubview(container)

    NSLayoutConstraint.activate(
      [
        columnsStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        columnsStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        columnsStack.topAnchor.constraint(equalTo: container.topAnchor),
        columnsStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),

        menuButton.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
        menuButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
        menuButton.widthAnchor.constraint(equalToConstant: 24),
        menuButton.heightAnchor.constraint(equalToConstant: 24),

        container.topAnchor.constraint(equalTo: view.topAnchor),
        container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      ]
    )

    render(values: model.values)

    observationTask = Task { [weak self, model] in
      let observations = Observations<[AdjustableMetric], Never> {
        model.values
      }

      for await change in observations {
        guard let self else { return }
        render(values: change)
        restoreFocusIfNeeded()
      }
    }
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    observeFirstResponder()
    updateFocusedRow()
  }

  override func keyDown(with event: NSEvent) {
    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
      super.keyDown(with: event)
      return
    }
    switch Int(event.keyCode) {
    case kVK_ANSI_H:
      decrease(nil)
    case kVK_ANSI_J:
      minimize(nil)
    case kVK_ANSI_K:
      maximize(nil)
    case kVK_ANSI_L:
      increase(nil)
    case kVK_ANSI_M:
      toggleMute(nil)
    default:
      super.keyDown(with: event)
    }
  }

  @IBAction
  func increase(_: Any?) {
    guard let kind = focusedKind else { return }
    model.increase(kind)
  }

  @IBAction
  func decrease(_: Any?) {
    guard let kind = focusedKind else { return }
    model.decrease(kind)
  }

  @IBAction
  func minimize(_: Any?) {
    guard let kind = focusedKind else { return }
    model.minimize(kind)
  }

  @IBAction
  func maximize(_: Any?) {
    guard let kind = focusedKind else { return }
    model.maximize(kind)
  }

  @IBAction
  func toggleMute(_: Any?) {
    guard let kind = focusedKind else { return }
    model.toggleMute(kind)
  }

  @objc
  func changeSliderValue(_ sender: NSSlider) {
    guard let kind = sliderKindsByIdentifier[ObjectIdentifier(sender)] else { return }
    if view.window?.firstResponder !== sender {
      view.window?.makeFirstResponder(sender)
    }
    model.setValue(kind: kind, value: sender.floatValue)
  }

  @objc
  func iconButtonPressed(_ sender: NSButton) {
    guard let kind = iconKindsByIdentifier[ObjectIdentifier(sender)] else { return }
    model.toggleMute(kind)
  }

  @objc
  func showGeneralMenu(_ sender: NSButton) {
    let menu = NSMenu.general()
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
  }

  override func cancelOperation(_: Any?) {
    onDismiss()
  }

  // MARK: Private

  private struct RowViews {
    let background: NSView
    let title: NSTextField
    let valueLabel: NSTextField
    let iconButton: NSButton
    let slider: NSSlider
    var imageName: String
  }

  private let model: Model
  private let onDismiss: () -> Void

  private let container: NSView = {
    let view = IslandContainerView()
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private let columnsStack: NSStackView = {
    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.alignment = .top
    stack.spacing = 10
    stack.edgeInsets = .init(top: 44, left: 10, bottom: 14, right: 10)
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
  }()

  private lazy var menuButton: NSButton = {
    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
    let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Menu")?
      .withSymbolConfiguration(config)
    let button = NSButton(image: image ?? .init(), target: self, action: #selector(showGeneralMenu(_:)))
    button.isBordered = false
    button.contentTintColor = .white.withAlphaComponent(0.55)
    button.refusesFirstResponder = true
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }()

  private var rowsByKind = [AdjustableMetric.Kind: RowViews]()
  private var sliderKindsByIdentifier = [ObjectIdentifier: AdjustableMetric.Kind]()
  private var iconKindsByIdentifier = [ObjectIdentifier: AdjustableMetric.Kind]()
  private var visibleMetricKinds = [AdjustableMetric.Kind]()
  private var observationTask: Task<Void, Never>?
  private var firstResponderObservation: NSKeyValueObservation?

  private var focusedKind: AdjustableMetric.Kind? {
    guard let slider = (view.window?.firstResponder as? NSSlider) ?? firstSlider else { return nil }
    return sliderKindsByIdentifier[ObjectIdentifier(slider)]
  }

  private func observeFirstResponder() {
    guard firstResponderObservation == nil, let window = view.window else { return }
    firstResponderObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in
        self?.updateFocusedRow()
      }
    }
  }

  /// Rebuilding the rows discards the focused slider, so hand focus back to the first one.
  private func restoreFocusIfNeeded() {
    guard let window = view.window else { return }
    window.recalculateKeyViewLoop()
    if window.isKeyWindow, !(window.firstResponder is NSSlider), let firstSlider {
      window.makeFirstResponder(firstSlider)
    }
    updateFocusedRow()
  }

  private func updateFocusedRow() {
    let activeKind = focusedKind
    for metric in model.values {
      guard let row = rowsByKind[metric.id] else { continue }
      applyStyle(to: row, metric: metric, isFocused: metric.id == activeKind)
    }
  }

  private func applyStyle(to row: RowViews, metric: AdjustableMetric, isFocused: Bool) {
    let isMuted: Bool = switch metric.kind {
    case .outputDevice: metric.isMuted
    case .displayDevice: false
    }

    row.background.layer?.backgroundColor = isFocused
      ? NSColor.white.withAlphaComponent(0.10).cgColor
      : NSColor.clear.cgColor

    row.title.textColor = isFocused
      ? .white.withAlphaComponent(0.95)
      : .white.withAlphaComponent(0.62)

    row.valueLabel.textColor = isMuted
      ? .white.withAlphaComponent(0.35)
      : .white.withAlphaComponent(isFocused ? 0.72 : 0.45)

    row.iconButton.contentTintColor = isMuted
      ? .white.withAlphaComponent(0.35)
      : .white.withAlphaComponent(isFocused ? 0.95 : 0.7)

    row.slider.trackFillColor = isMuted
      ? .white.withAlphaComponent(0.22)
      : .white
  }

  private func render(values: [AdjustableMetric]) {
    let activeKind = focusedKind
    for value in values {
      guard var row = rowsByKind[value.id] else { continue }
      row.slider.floatValue = value.currentValue
      if row.title.stringValue != value.deviceName {
        row.title.stringValue = value.deviceName
        row.slider.setAccessibilityLabel(value.deviceName)
      }
      if row.valueLabel.stringValue != value.formattedValue {
        row.valueLabel.stringValue = value.formattedValue
      }
      if row.imageName != value.imageName {
        row.imageName = value.imageName
        row.iconButton.image = Self.makeSymbolImage(
          name: value.imageName,
          accessibilityDescription: value.imageAccessibilityDescription,
        )
        rowsByKind[value.id] = row
      }
      applyStyle(to: row, metric: value, isFocused: value.id == activeKind)
    }

    let metricKinds = values.map(\.id)
    guard metricKinds != visibleMetricKinds else { return }

    visibleMetricKinds = metricKinds
    sliderKindsByIdentifier.removeAll()
    iconKindsByIdentifier.removeAll()
    rowsByKind.removeAll()

    for arrangedSubview in columnsStack.arrangedSubviews {
      columnsStack.removeArrangedSubview(arrangedSubview)
      arrangedSubview.removeFromSuperview()
    }

    let audioMetrics = values.filter {
      if case .outputDevice = $0.kind { return true }
      return false
    }
    let displayMetrics = values.filter {
      if case .displayDevice = $0.kind { return true }
      return false
    }

    let columnWidth: CGFloat = .knobbyWidth - 20
    let focusedTarget = activeKind ?? values.first?.id

    if !audioMetrics.isEmpty {
      let audioColumn = makeColumn(metrics: audioMetrics, width: columnWidth, focusedKind: focusedTarget)
      columnsStack.addArrangedSubview(audioColumn)
    }

    if !audioMetrics.isEmpty && !displayMetrics.isEmpty {
      let divider = NSView()
      divider.wantsLayer = true
      divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
      divider.translatesAutoresizingMaskIntoConstraints = false
      columnsStack.addArrangedSubview(divider)
      NSLayoutConstraint.activate([
        divider.widthAnchor.constraint(equalToConstant: 1),
        divider.heightAnchor.constraint(equalTo: columnsStack.heightAnchor, constant: -68),
      ])
    }

    if !displayMetrics.isEmpty {
      let displayColumn = makeColumn(metrics: displayMetrics, width: columnWidth, focusedKind: focusedTarget)
      columnsStack.addArrangedSubview(displayColumn)
    }
  }

  private func makeColumn(
    metrics: [AdjustableMetric],
    width: CGFloat,
    focusedKind: AdjustableMetric.Kind?,
  ) -> NSStackView {
    let column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    column.translatesAutoresizingMaskIntoConstraints = false

    for metric in metrics {
      let isAudio: Bool = switch metric.kind {
      case .outputDevice: true
      case .displayDevice: false
      }

      let title = NSTextField(labelWithString: metric.deviceName)
      title.font = .systemFont(ofSize: 12, weight: .medium)
      title.lineBreakMode = .byTruncatingTail
      title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

      let valueLabel = NSTextField(labelWithString: metric.formattedValue)
      valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
      valueLabel.alignment = .right
      valueLabel.setContentHuggingPriority(.required, for: .horizontal)

      let header = NSStackView(views: [title, valueLabel])
      header.orientation = .horizontal
      header.alignment = .firstBaseline
      header.distribution = .fill
      header.spacing = 8

      let iconImage = Self.makeSymbolImage(
        name: metric.imageName,
        accessibilityDescription: metric.imageAccessibilityDescription,
      )
      let iconButton = NSButton(
        image: iconImage ?? .init(),
        target: isAudio ? self : nil,
        action: isAudio ? #selector(iconButtonPressed(_:)) : nil,
      )
      iconButton.isBordered = false
      iconButton.imagePosition = .imageOnly
      iconButton.refusesFirstResponder = true
      iconButton.translatesAutoresizingMaskIntoConstraints = false

      let slider = NSSlider(
        value: Double(metric.currentValue),
        minValue: .zero,
        maxValue: 1,
        target: self,
        action: #selector(changeSliderValue),
      )
      slider.controlSize = .regular
      slider.setAccessibilityLabel(metric.deviceName)
      slider.setAccessibilityTitleUIElement(title)

      let controls = NSStackView(views: [iconButton, slider])
      controls.orientation = .horizontal
      controls.alignment = .centerY
      controls.spacing = 10

      let content = NSStackView(views: [header, controls])
      content.alignment = .leading
      content.orientation = .vertical
      content.spacing = 6
      content.translatesAutoresizingMaskIntoConstraints = false

      let rowBackground = NSView()
      rowBackground.wantsLayer = true
      rowBackground.layer?.cornerRadius = 12
      rowBackground.layer?.cornerCurve = .continuous
      rowBackground.translatesAutoresizingMaskIntoConstraints = false
      rowBackground.addSubview(content)

      let rowViews = RowViews(
        background: rowBackground,
        title: title,
        valueLabel: valueLabel,
        iconButton: iconButton,
        slider: slider,
        imageName: metric.imageName,
      )
      rowsByKind[metric.id] = rowViews
      sliderKindsByIdentifier[ObjectIdentifier(slider)] = metric.id
      if isAudio {
        iconKindsByIdentifier[ObjectIdentifier(iconButton)] = metric.id
      }

      applyStyle(to: rowViews, metric: metric, isFocused: metric.id == focusedKind)

      column.addArrangedSubview(rowBackground)

      NSLayoutConstraint.activate([
        iconButton.widthAnchor.constraint(equalToConstant: 20),
        iconButton.heightAnchor.constraint(equalToConstant: 20),
        header.widthAnchor.constraint(equalTo: content.widthAnchor),
        controls.widthAnchor.constraint(equalTo: content.widthAnchor),
        content.leadingAnchor.constraint(equalTo: rowBackground.leadingAnchor, constant: 10),
        content.trailingAnchor.constraint(equalTo: rowBackground.trailingAnchor, constant: -10),
        content.topAnchor.constraint(equalTo: rowBackground.topAnchor, constant: 8),
        content.bottomAnchor.constraint(equalTo: rowBackground.bottomAnchor, constant: -8),
        rowBackground.widthAnchor.constraint(equalToConstant: width),
      ])
    }

    return column
  }

  private static func makeSymbolImage(name: String, accessibilityDescription: String) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
    return NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)?
      .withSymbolConfiguration(config)
  }

}

// MARK: - IslandContainerView

private final class IslandContainerView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    appearance = NSAppearance(named: .darkAqua)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.cornerRadius = 24
    layer?.cornerCurve = .continuous
    layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

#Preview("2 Audio, 2 Displays") {
  let model = Model(
    audioToolboxClient: .init(
      outputDevices: {
        [
          .init(id: 1, name: "Studio Display Speakers"),
          .init(id: 2, name: "MacBook Pro Speakers"),
        ]
      },
      getVolume: { $0 == 1 ? 0.65 : 0.25 },
      setVolume: { _, _ in },
      isMuted: { $0 == 2 },
      setMuted: { _, _ in },
      observeOutputDevices: { _ in {} },
    ),
    brightnessClient: .init(
      displays: {
        [
          .init(id: 10, name: "Studio Display"),
          .init(id: 20, name: "Built-in Retina Display"),
        ]
      },
      getBrightness: { $0 == 10 ? 0.55 : 0.8 },
      setBrightness: { _, _ in },
      observeDisplays: { _ in {} },
    ),
  )
  ViewController(model: model)
}

#Preview("Asymmetric (3 Audio, 1 Display)") {
  let model = Model(
    audioToolboxClient: .init(
      outputDevices: {
        [
          .init(id: 1, name: "AirPods Pro"),
          .init(id: 2, name: "Studio Display Speakers"),
          .init(id: 3, name: "MacBook Pro Speakers"),
        ]
      },
      getVolume: {
        switch $0 {
        case 1: 0.72
        case 2: 0.45
        default: 0.15
        }
      },
      setVolume: { _, _ in },
      isMuted: { $0 == 3 },
      setMuted: { _, _ in },
      observeOutputDevices: { _ in {} },
    ),
    brightnessClient: .init(
      displays: {
        [.init(id: 10, name: "Built-in Retina Display")]
      },
      getBrightness: { _ in 0.8 },
      setBrightness: { _, _ in },
      observeDisplays: { _ in {} },
    ),
  )
  ViewController(model: model)
}
