import AppKit
import Carbon
import ComposableArchitecture
import Core
import CoreImage
import Foundation

final class ControlsView: NSView {

  // MARK: Lifecycle

  init(store: StoreOf<ControlsFeature>) {
    self.store = store
    super.init(frame: .zero)

    contentView.addSubview(columnsStack)
    contentView.addSubview(menuButton)
    notchView.addSubview(contentView)
    addSubview(notchView)

    let topConstraint = columnsStack.topAnchor.constraint(
      equalTo: contentView.topAnchor,
      constant: .CONTROLS_TOP_PADDING,
    )
    contentTopConstraint = topConstraint

    NSLayoutConstraint.activate(
      [
        contentView.leadingAnchor.constraint(equalTo: notchView.leadingAnchor),
        contentView.trailingAnchor.constraint(equalTo: notchView.trailingAnchor),
        contentView.topAnchor.constraint(equalTo: notchView.topAnchor),
        contentView.bottomAnchor.constraint(equalTo: notchView.bottomAnchor),

        columnsStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: .CONTROLS_HORIZONTAL_PADDING),
        columnsStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -.CONTROLS_HORIZONTAL_PADDING),
        topConstraint,
        columnsStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -.CONTROLS_BOTTOM_PADDING),

        menuButton.centerYAnchor.constraint(equalTo: columnsStack.topAnchor, constant: .CONTROLS_MENU_BUTTON_TOP_OFFSET),
        menuButton.trailingAnchor.constraint(
          equalTo: columnsStack.trailingAnchor,
          constant: -.CONTROLS_MENU_BUTTON_TRAILING_PADDING,
        ),
        menuButton.widthAnchor.constraint(equalToConstant: .CONTROLS_MENU_BUTTON_SIZE),
        menuButton.heightAnchor.constraint(equalToConstant: .CONTROLS_MENU_BUTTON_SIZE),

        notchView.topAnchor.constraint(equalTo: topAnchor),
        notchView.centerXAnchor.constraint(equalTo: centerXAnchor),
      ]
    )

    observeToken = observe { [weak self] in
      guard let self else { return }
      let didRebuild = render(
        controls: Array(store.controls),
        audioControls: store.audioControls,
        displayControls: store.displayControls,
        focusedKind: store.effectiveFocusedKind,
      )
      if didRebuild {
        onContentSizeChange?()
        restoreFocusIfNeeded()
      }
    }
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  isolated deinit {
    observeToken = nil
    firstResponderObservation?.invalidate()
  }

  // MARK: Internal

  var onContentSizeChange: (() -> Void)?

  var firstSlider: NSSlider? {
    guard let kind = visibleControlKinds.first else { return nil }
    return rowsByKind[kind]?.slider
  }

  var preferredPanelSize: NSSize {
    notchView.layoutSubtreeIfNeeded()
    let size = notchView.fittingSize
    return NSSize(
      width: ceil(size.width) + .PANEL_ANIMATION_OVERSHOOT_PADDING * 2,
      height: ceil(size.height) + .PANEL_ANIMATION_OVERSHOOT_PADDING,
    )
  }

  func updateTopInset(for screen: NSScreen?) {
    contentTopConstraint?.constant = (screen?.safeAreaInsets.top ?? 0) + .CONTROLS_TOP_PADDING
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    firstResponderObservation?.invalidate()
    firstResponderObservation = nil
    observeFirstResponder()
    syncFocusFromResponder()
  }

  override func keyDown(with event: NSEvent) {
    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
      super.keyDown(with: event)
      return
    }
    switch Int(event.keyCode) {
    case kVK_ANSI_H:
      store.send(.decreaseKeyPressed)
    case kVK_ANSI_J:
      store.send(.minimizeKeyPressed)
    case kVK_ANSI_K:
      store.send(.maximizeKeyPressed)
    case kVK_ANSI_L:
      store.send(.increaseKeyPressed)
    case kVK_ANSI_M:
      store.send(.muteKeyPressed)
    default:
      super.keyDown(with: event)
    }
  }

  @objc
  func showGeneralMenu(_ sender: NSButton) {
    guard let menu = (NSApp.delegate as? AppDelegate)?.generalMenuButton.menu else { return }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + .CONTROLS_MENU_POPUP_OFFSET), in: sender)
  }

  override func cancelOperation(_: Any?) {
    store.send(.cancelPressed)
  }

  func animateControlsIn(onComplete: (@MainActor () -> Void)? = nil) {
    guard let layer = contentView.layer else {
      onComplete?()
      return
    }
    controlsAnimationID += 1
    let animationID = controlsAnimationID

    let isInterrupting = layer.animation(forKey: .CONTROLS_OPACITY_ANIMATION_KEY) != nil
      || layer.animation(forKey: .CONTROLS_BLUR_ANIMATION_KEY) != nil
    let fromOpacity: Float = isInterrupting
      ? (layer.presentation()?.opacity ?? layer.opacity)
      : 0
    let fromBlur: CGFloat = isInterrupting
      ? ((layer.presentation()?.value(forKeyPath: .CONTROLS_BLUR_KEY_PATH) as? CGFloat) ?? .CONTROLS_BLUR_RADIUS)
      : .CONTROLS_BLUR_RADIUS

    let delay: CFTimeInterval = isInterrupting ? 0 : .CONTROLS_IN_DELAY
    let duration: CFTimeInterval = isInterrupting ? .CONTROLS_IN_INTERRUPTED_DURATION : .CONTROLS_IN_DURATION

    attachControlsBlurFilter(radius: 0)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 1
    layer.setValue(0, forKeyPath: .CONTROLS_BLUR_KEY_PATH)
    CATransaction.commit()

    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      Task { @MainActor [weak self] in
        guard let self, controlsAnimationID == animationID else { return }
        contentView.contentFilters = []
        onComplete?()
      }
    }

    let beginTime = delay > 0 ? CACurrentMediaTime() + delay : 0

    let opacityAnimation = CABasicAnimation(keyPath: "opacity")
    opacityAnimation.fromValue = fromOpacity
    opacityAnimation.toValue = Float(1)
    opacityAnimation.duration = duration
    opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if delay > 0 {
      opacityAnimation.beginTime = beginTime
      opacityAnimation.fillMode = .backwards
    }
    layer.add(opacityAnimation, forKey: .CONTROLS_OPACITY_ANIMATION_KEY)

    let blurAnimation = CABasicAnimation(keyPath: .CONTROLS_BLUR_KEY_PATH)
    blurAnimation.fromValue = fromBlur
    blurAnimation.toValue = CGFloat(0)
    blurAnimation.duration = duration
    blurAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if delay > 0 {
      blurAnimation.beginTime = beginTime
      blurAnimation.fillMode = .backwards
    }
    layer.add(blurAnimation, forKey: .CONTROLS_BLUR_ANIMATION_KEY)

    CATransaction.commit()
  }

  func animateControlsOut() {
    guard let layer = contentView.layer else { return }
    controlsAnimationID += 1

    let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
    let fromBlur = (layer.presentation()?.value(forKeyPath: .CONTROLS_BLUR_KEY_PATH) as? CGFloat) ?? 0

    attachControlsBlurFilter(radius: .CONTROLS_BLUR_RADIUS)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 0
    layer.setValue(CGFloat.CONTROLS_BLUR_RADIUS, forKeyPath: .CONTROLS_BLUR_KEY_PATH)
    CATransaction.commit()

    let opacityAnimation = CABasicAnimation(keyPath: "opacity")
    opacityAnimation.fromValue = fromOpacity
    opacityAnimation.toValue = Float(0)
    opacityAnimation.duration = .CONTROLS_OUT_DURATION
    opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(opacityAnimation, forKey: .CONTROLS_OPACITY_ANIMATION_KEY)

    let blurAnimation = CABasicAnimation(keyPath: .CONTROLS_BLUR_KEY_PATH)
    blurAnimation.fromValue = fromBlur
    blurAnimation.toValue = CGFloat.CONTROLS_BLUR_RADIUS
    blurAnimation.duration = .CONTROLS_OUT_DURATION
    blurAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(blurAnimation, forKey: .CONTROLS_BLUR_ANIMATION_KEY)
  }

  func resetControlsAnimation() {
    controlsAnimationID += 1
    guard let layer = contentView.layer else { return }
    layer.removeAnimation(forKey: .CONTROLS_OPACITY_ANIMATION_KEY)
    layer.removeAnimation(forKey: .CONTROLS_BLUR_ANIMATION_KEY)
    contentView.contentFilters = []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 1
    CATransaction.commit()
  }

  // MARK: Private

  private let store: StoreOf<ControlsFeature>

  private let notchView: NSView = {
    let view = NSView()
    view.appearance = NSAppearance(named: .darkAqua)
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.CONTROLS_BACKGROUND.cgColor
    view.layer?.cornerRadius = .CONTROLS_CORNER_RADIUS
    view.layer?.cornerCurve = .continuous
    view.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    view.layer?.masksToBounds = true
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private let contentView: NSView = {
    let view = NSView()
    view.wantsLayer = true
    view.layerUsesCoreImageFilters = true
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private let columnsStack: NSStackView = {
    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.alignment = .top
    stack.spacing = .CONTROLS_COLUMN_SPACING
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
  }()

  private lazy var menuButton: NSButton = {
    let config = NSImage.SymbolConfiguration(textStyle: .body)
    let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Menu")?
      .withSymbolConfiguration(config)
    let button = NSButton(image: image ?? NSImage(), target: self, action: #selector(showGeneralMenu(_:)))
    button.isBordered = false
    button.contentTintColor = .CONTROLS_MENU_BUTTON_TINT
    button.refusesFirstResponder = true
    button.translatesAutoresizingMaskIntoConstraints = false
    return button
  }()

  private var rowsByKind = [DeviceControl.Kind: ControlRowView]()
  private var kindsBySliderIdentifier = [ObjectIdentifier: DeviceControl.Kind]()
  private var visibleControlKinds = [DeviceControl.Kind]()
  private var observeToken: ObserveToken?
  private var firstResponderObservation: NSKeyValueObservation?
  private var contentTopConstraint: NSLayoutConstraint?
  private var controlsAnimationID = 0

  private lazy var blurFilter: CIFilter? = {
    guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
    filter.name = .CONTROLS_BLUR_FILTER_NAME
    filter.setDefaults()
    return filter
  }()

  private func attachControlsBlurFilter(radius: CGFloat) {
    guard let blurFilter else { return }
    blurFilter.setValue(radius, forKey: kCIInputRadiusKey)
    if contentView.contentFilters.isEmpty {
      contentView.contentFilters = [blurFilter]
    }
  }

  private func observeFirstResponder() {
    guard firstResponderObservation == nil, let window else { return }
    firstResponderObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in
        self?.syncFocusFromResponder()
      }
    }
  }

  private func syncFocusFromResponder() {
    guard let slider = window?.firstResponder as? NSSlider else { return }
    let kind = kindsBySliderIdentifier[ObjectIdentifier(slider)]
    if kind != store.focusedKind {
      store.send(.focusChanged(kind))
    }
  }

  private func restoreFocusIfNeeded() {
    guard let window else { return }
    window.recalculateKeyViewLoop()
    if window.isKeyWindow, !(window.firstResponder is NSSlider), let firstSlider {
      window.makeFirstResponder(firstSlider)
    }
  }

  private func render(
    controls: [DeviceControl],
    audioControls: [DeviceControl],
    displayControls: [DeviceControl],
    focusedKind: DeviceControl.Kind?,
  ) -> Bool {
    for control in controls {
      rowsByKind[control.id]?.configure(control: control, isFocused: control.id == focusedKind)
    }

    let controlKinds = controls.map(\.id)
    guard controlKinds != visibleControlKinds || columnsStack.arrangedSubviews.isEmpty else {
      return false
    }

    visibleControlKinds = controlKinds
    kindsBySliderIdentifier.removeAll()
    rowsByKind.removeAll()

    for arrangedSubview in columnsStack.arrangedSubviews {
      columnsStack.removeArrangedSubview(arrangedSubview)
      arrangedSubview.removeFromSuperview()
    }

    let columnWidth: CGFloat = .KNOBBY_WIDTH - .CONTROLS_HORIZONTAL_PADDING * 2

    if audioControls.isEmpty, displayControls.isEmpty {
      columnsStack.addArrangedSubview(makeEmptyState(width: columnWidth))
      return true
    }

    if !audioControls.isEmpty {
      columnsStack.addArrangedSubview(
        makeColumn(title: .VOLUME_SECTION_TITLE, controls: audioControls, width: columnWidth, focusedKind: focusedKind)
      )
    }

    if !audioControls.isEmpty, !displayControls.isEmpty {
      let divider = NSBox()
      divider.boxType = .separator
      divider.translatesAutoresizingMaskIntoConstraints = false
      columnsStack.addArrangedSubview(divider)
      NSLayoutConstraint.activate([
        divider.widthAnchor.constraint(equalToConstant: .CONTROLS_DIVIDER_WIDTH),
        divider.bottomAnchor.constraint(equalTo: columnsStack.bottomAnchor, constant: -.CONTROLS_DIVIDER_BOTTOM_PADDING),
      ])
    }

    if !displayControls.isEmpty {
      columnsStack.addArrangedSubview(
        makeColumn(title: .BRIGHTNESS_SECTION_TITLE, controls: displayControls, width: columnWidth, focusedKind: focusedKind)
      )
    }

    return true
  }

  private func makeEmptyState(width: CGFloat) -> NSView {
    let label = NSTextField(labelWithString: .NO_CONTROLS_TITLE)
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    label.textColor = .CONTROLS_HEADER_TEXT
    label.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: .ROW_HORIZONTAL_PADDING),
      label.trailingAnchor.constraint(
        lessThanOrEqualTo: container.trailingAnchor,
        constant: -(.CONTROLS_MENU_BUTTON_SIZE + .CONTROLS_MENU_BUTTON_TRAILING_PADDING + .ROW_HORIZONTAL_PADDING),
      ),
      label.topAnchor.constraint(equalTo: container.topAnchor),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -.CONTROLS_HEADER_BOTTOM_PADDING),
      container.widthAnchor.constraint(equalToConstant: width),
    ])
    return container
  }

  private func makeColumn(
    title: String,
    controls: [DeviceControl],
    width: CGFloat,
    focusedKind: DeviceControl.Kind?,
  ) -> NSStackView {
    let column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = .CONTROLS_ROW_SPACING
    column.translatesAutoresizingMaskIntoConstraints = false

    let headerLabel = NSTextField(labelWithString: title)
    headerLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    headerLabel.textColor = .CONTROLS_HEADER_TEXT
    headerLabel.translatesAutoresizingMaskIntoConstraints = false

    let headerContainer = NSView()
    headerContainer.translatesAutoresizingMaskIntoConstraints = false
    headerContainer.addSubview(headerLabel)
    NSLayoutConstraint.activate([
      headerLabel.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor, constant: .ROW_HORIZONTAL_PADDING),
      headerLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: headerContainer.trailingAnchor,
        constant: -.ROW_HORIZONTAL_PADDING,
      ),
      headerLabel.topAnchor.constraint(equalTo: headerContainer.topAnchor),
      headerLabel.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor, constant: -.CONTROLS_HEADER_BOTTOM_PADDING),
      headerContainer.widthAnchor.constraint(equalToConstant: width),
    ])
    column.addArrangedSubview(headerContainer)

    for control in controls {
      let controlID = control.id
      let row = ControlRowView(
        control: control,
        width: width,
        onSliderChange: { [store] newValue in
          store.send(.sliderChanged(controlID, newValue))
        },
        onMuteTap: { [store] in
          store.send(.muteButtonTapped(controlID))
        },
      )
      row.configure(control: control, isFocused: control.id == focusedKind)
      rowsByKind[control.id] = row
      kindsBySliderIdentifier[ObjectIdentifier(row.slider)] = control.id
      column.addArrangedSubview(row)
    }

    return column
  }

}

// MARK: - Previews

#Preview("2 Audio, 2 Displays") {
  ControlsView(
    store: Store(
      initialState: ControlsFeature.State(
        controls: [
          DeviceControl(kind: .audioOutput(1), deviceName: "Studio Display Speakers", currentValue: 0.65),
          DeviceControl(kind: .audioOutput(2), deviceName: "MacBook Pro Speakers", currentValue: 0.25, isMuted: true),
          DeviceControl(kind: .display(10), deviceName: "Studio Display", currentValue: 0.55),
          DeviceControl(kind: .display(20), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ]
      )
    ) {
      ControlsFeature()
    }
  )
}

#Preview("Asymmetric (3 Audio, 1 Display)") {
  ControlsView(
    store: Store(
      initialState: ControlsFeature.State(
        controls: [
          DeviceControl(kind: .audioOutput(1), deviceName: "AirPods Pro", currentValue: 0.72),
          DeviceControl(kind: .audioOutput(2), deviceName: "Studio Display Speakers", currentValue: 0.45),
          DeviceControl(kind: .audioOutput(3), deviceName: "MacBook Pro Speakers", currentValue: 0.15, isMuted: true),
          DeviceControl(kind: .display(10), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ]
      )
    ) {
      ControlsFeature()
    }
  )
}
