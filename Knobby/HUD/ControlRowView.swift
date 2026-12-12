import AppKit

final class ControlRowView: NSView {

  // MARK: Lifecycle

  init(
    control: DeviceControl,
    width: CGFloat,
    onSliderChange: @escaping (Float) -> Void,
    onMuteTap: @escaping () -> Void,
  ) {
    self.onSliderChange = onSliderChange
    self.onMuteTap = onMuteTap
    self.currentImageName = control.imageName
    super.init(frame: .zero)

    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.cornerCurve = .continuous
    translatesAutoresizingMaskIntoConstraints = false

    titleLabel.stringValue = control.deviceName
    titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    valueLabel.stringValue = control.formattedValue
    valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    valueLabel.alignment = .right
    valueLabel.setContentHuggingPriority(.required, for: .horizontal)

    let header = NSStackView(views: [titleLabel, valueLabel])
    header.orientation = .horizontal
    header.alignment = .firstBaseline
    header.distribution = .fill
    header.spacing = 8

    iconButton.image = Self.makeSymbolImage(
      name: control.imageName,
      accessibilityDescription: control.imageAccessibilityDescription,
    ) ?? .init()
    iconButton.isBordered = false
    iconButton.imagePosition = .imageOnly
    iconButton.refusesFirstResponder = true
    iconButton.translatesAutoresizingMaskIntoConstraints = false
    if control.isAudio {
      iconButton.target = self
      iconButton.action = #selector(iconButtonPressed)
    }

    slider.minValue = .zero
    slider.maxValue = 1
    slider.floatValue = control.currentValue
    slider.controlSize = .regular
    slider.target = self
    slider.action = #selector(sliderChanged)
    slider.setAccessibilityLabel(control.deviceName)
    slider.setAccessibilityTitleUIElement(titleLabel)

    let controlsRow = NSStackView(views: [iconButton, slider])
    controlsRow.orientation = .horizontal
    controlsRow.alignment = .centerY
    controlsRow.spacing = 10

    let content = NSStackView(views: [header, controlsRow])
    content.alignment = .leading
    content.orientation = .vertical
    content.spacing = 6
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)

    NSLayoutConstraint.activate([
      iconButton.widthAnchor.constraint(equalToConstant: 20),
      iconButton.heightAnchor.constraint(equalToConstant: 20),
      header.widthAnchor.constraint(equalTo: content.widthAnchor),
      controlsRow.widthAnchor.constraint(equalTo: content.widthAnchor),
      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      content.topAnchor.constraint(equalTo: topAnchor, constant: 8),
      content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      widthAnchor.constraint(equalToConstant: width),
    ])
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // MARK: Internal

  let slider = NSSlider()

  func configure(control: DeviceControl, isFocused: Bool) {
    slider.floatValue = control.currentValue

    if titleLabel.stringValue != control.deviceName {
      titleLabel.stringValue = control.deviceName
      slider.setAccessibilityLabel(control.deviceName)
    }

    if valueLabel.stringValue != control.formattedValue {
      valueLabel.stringValue = control.formattedValue
    }

    if currentImageName != control.imageName {
      currentImageName = control.imageName
      iconButton.image = Self.makeSymbolImage(
        name: control.imageName,
        accessibilityDescription: control.imageAccessibilityDescription,
      )
    }

    let isMuted = control.isAudio && control.isMuted

    layer?.backgroundColor = isFocused
      ? NSColor.white.withAlphaComponent(0.10).cgColor
      : NSColor.clear.cgColor

    titleLabel.textColor = isFocused
      ? .white.withAlphaComponent(0.95)
      : .white.withAlphaComponent(0.62)

    valueLabel.textColor = isMuted
      ? .white.withAlphaComponent(0.35)
      : .white.withAlphaComponent(isFocused ? 0.72 : 0.45)

    iconButton.contentTintColor = isMuted
      ? .white.withAlphaComponent(0.35)
      : .white.withAlphaComponent(isFocused ? 0.95 : 0.7)

    slider.trackFillColor = isMuted
      ? .white.withAlphaComponent(0.22)
      : .white
  }

  // MARK: Private

  private let titleLabel = NSTextField(labelWithString: "")
  private let valueLabel = NSTextField(labelWithString: "")
  private let iconButton = NSButton()
  private let onSliderChange: (Float) -> Void
  private let onMuteTap: () -> Void
  private var currentImageName: String

  @objc
  private func sliderChanged() {
    if window?.firstResponder !== slider {
      window?.makeFirstResponder(slider)
    }
    onSliderChange(slider.floatValue)
  }

  @objc
  private func iconButtonPressed() {
    onMuteTap()
  }

  private static func makeSymbolImage(name: String, accessibilityDescription: String) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
    return NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)?
      .withSymbolConfiguration(config)
  }

}
