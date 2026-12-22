import AppKit
import Core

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
    layer?.cornerRadius = .ROW_CORNER_RADIUS
    layer?.cornerCurve = .continuous
    translatesAutoresizingMaskIntoConstraints = false

    titleLabel.stringValue = control.deviceName
    titleLabel.font = .preferredFont(forTextStyle: .callout)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    valueLabel.stringValue = control.formattedValue
    valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
    valueLabel.alignment = .right
    valueLabel.setContentHuggingPriority(.required, for: .horizontal)

    let header = NSStackView(views: [titleLabel, valueLabel])
    header.orientation = .horizontal
    header.alignment = .firstBaseline
    header.distribution = .fill
    header.spacing = .ROW_HEADER_SPACING

    iconImageView.image = Self.makeSymbolImage(
      name: control.imageName,
      accessibilityDescription: control.imageAccessibilityDescription,
    )
    iconImageView.translatesAutoresizingMaskIntoConstraints = false

    iconButton.title = ""
    iconButton.isBordered = false
    iconButton.refusesFirstResponder = true
    iconButton.translatesAutoresizingMaskIntoConstraints = false
    iconButton.setAccessibilityLabel(control.imageAccessibilityDescription)
    iconButton.addSubview(iconImageView)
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
    controlsRow.spacing = .ROW_CONTROLS_SPACING

    let content = NSStackView(views: [header, controlsRow])
    content.alignment = .leading
    content.orientation = .vertical
    content.spacing = .ROW_CONTENT_SPACING
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)

    NSLayoutConstraint.activate([
      iconButton.widthAnchor.constraint(equalToConstant: .ROW_ICON_SIZE),
      iconButton.heightAnchor.constraint(equalToConstant: .ROW_ICON_SIZE),
      iconImageView.centerXAnchor.constraint(equalTo: iconButton.centerXAnchor),
      iconImageView.centerYAnchor.constraint(equalTo: iconButton.centerYAnchor),
      header.widthAnchor.constraint(equalTo: content.widthAnchor),
      controlsRow.widthAnchor.constraint(equalTo: content.widthAnchor),
      content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: .ROW_HORIZONTAL_PADDING),
      content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -.ROW_HORIZONTAL_PADDING),
      content.topAnchor.constraint(equalTo: topAnchor, constant: .ROW_VERTICAL_PADDING),
      content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -.ROW_VERTICAL_PADDING),
      widthAnchor.constraint(equalToConstant: width),
    ])
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // MARK: Internal

  let slider = NSSlider()

  func configure(control: DeviceControl, isFocused: Bool) {
    if !(slider.cell?.isHighlighted ?? false) {
      slider.floatValue = control.currentValue
    }

    if titleLabel.stringValue != control.deviceName {
      titleLabel.stringValue = control.deviceName
      slider.setAccessibilityLabel(control.deviceName)
    }

    if valueLabel.stringValue != control.formattedValue {
      valueLabel.stringValue = control.formattedValue
    }

    if currentImageName != control.imageName {
      currentImageName = control.imageName
      iconButton.setAccessibilityLabel(control.imageAccessibilityDescription)
      if let image = Self.makeSymbolImage(
        name: control.imageName,
        accessibilityDescription: control.imageAccessibilityDescription,
      ) {
        iconImageView.setSymbolImage(image, contentTransition: .replace)
      }
    }

    let isMuted = control.isAudio && control.isMuted
    isRowFocused = isFocused
    updateHighlightFill()

    titleLabel.textColor = isFocused ? .ROW_TITLE_FOCUSED : .ROW_TITLE_UNFOCUSED

    valueLabel.textColor = isMuted
      ? .ROW_VALUE_MUTED
      : (isFocused ? .ROW_VALUE_FOCUSED : .ROW_VALUE_UNFOCUSED)

    iconImageView.contentTintColor = isMuted
      ? .ROW_ICON_MUTED
      : (isFocused ? .ROW_ICON_FOCUSED : .ROW_ICON_UNFOCUSED)

    slider.trackFillColor = isMuted ? .ROW_SLIDER_FILL_MUTED : .ROW_SLIDER_FILL_ACTIVE
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateHighlightFill()
  }

  // MARK: Private

  private let titleLabel = NSTextField(labelWithString: "")
  private let valueLabel = NSTextField(labelWithString: "")
  private let iconButton = NSButton()
  private let iconImageView = NSImageView()
  private let onSliderChange: (Float) -> Void
  private let onMuteTap: () -> Void
  private var currentImageName: String
  private var isRowFocused = false

  private func updateHighlightFill() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = isRowFocused
        ? NSColor.ROW_FOCUSED_BACKGROUND.cgColor
        : NSColor.ROW_UNFOCUSED_BACKGROUND.cgColor
    }
  }

  @objc
  private func sliderChanged() {
    if window?.firstResponder !== slider {
      window?.makeFirstResponder(slider)
    }
    onSliderChange(slider.floatValue)
  }

  @objc
  private func iconButtonPressed() {
    if window?.firstResponder !== slider {
      window?.makeFirstResponder(slider)
    }
    onMuteTap()
  }

  private static func makeSymbolImage(name: String, accessibilityDescription: String) -> NSImage? {
    let config = NSImage.SymbolConfiguration(textStyle: .body)
    return NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)?
      .withSymbolConfiguration(config)
  }

}
