import AppKit
import Carbon
import ComposableArchitecture
import CoreImage
import Foundation

final class ControlsViewController: NSViewController {

  // MARK: Lifecycle

  init(store: StoreOf<ControlsFeature>) {
    self.store = store
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder _: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  isolated deinit {
    observeToken = nil
    firstResponderObservation?.invalidate()
  }

  // MARK: Internal

  var firstSlider: NSSlider? {
    guard let kind = visibleControlKinds.first else { return nil }
    return rowsByKind[kind]?.slider
  }

  func updateTopInset(for screen: NSScreen?) {
    contentTopConstraint?.constant = (screen?.safeAreaInsets.top ?? 0) + .CONTROLS_TOP_PADDING
  }

  override func loadView() {
    view = NSView()
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    contentContainer.addSubview(columnsStack)
    contentContainer.addSubview(menuButton)
    container.addSubview(contentContainer)
    view.addSubview(container)

    let topConstraint = columnsStack.topAnchor.constraint(
      equalTo: contentContainer.topAnchor,
      constant: .CONTROLS_TOP_PADDING,
    )
    contentTopConstraint = topConstraint

    NSLayoutConstraint.activate(
      [
        contentContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        contentContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        contentContainer.topAnchor.constraint(equalTo: container.topAnchor),
        contentContainer.bottomAnchor.constraint(equalTo: container.bottomAnchor),

        columnsStack.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: .CONTROLS_HORIZONTAL_PADDING),
        columnsStack.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -.CONTROLS_HORIZONTAL_PADDING),
        topConstraint,
        columnsStack.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor, constant: -.CONTROLS_BOTTOM_PADDING),

        menuButton.centerYAnchor.constraint(equalTo: columnsStack.topAnchor, constant: .CONTROLS_MENU_BUTTON_TOP_OFFSET),
        menuButton.trailingAnchor.constraint(equalTo: columnsStack.trailingAnchor, constant: -.CONTROLS_MENU_BUTTON_TRAILING_PADDING),
        menuButton.widthAnchor.constraint(equalToConstant: .CONTROLS_MENU_BUTTON_SIZE),
        menuButton.heightAnchor.constraint(equalToConstant: .CONTROLS_MENU_BUTTON_SIZE),

        container.topAnchor.constraint(equalTo: view.topAnchor),
        container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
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
        restoreFocusIfNeeded()
      }
    }
  }

  override func viewDidAppear() {
    super.viewDidAppear()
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

  func animateControlsIn() {
    guard let layer = contentContainer.layer else { return }
    controlsAnimationID += 1
    let animationID = controlsAnimationID

    let isInterrupting = layer.animation(forKey: Self.controlsOpacityAnimationKey) != nil
      || layer.animation(forKey: Self.controlsBlurAnimationKey) != nil
    let fromOpacity: Float = isInterrupting
      ? (layer.presentation()?.opacity ?? layer.opacity)
      : 0
    let fromBlur: CGFloat = isInterrupting
      ? ((layer.presentation()?.value(forKeyPath: Self.controlsBlurKeyPath) as? CGFloat) ?? Self.controlsBlurRadius)
      : Self.controlsBlurRadius

    let delay: CFTimeInterval = isInterrupting ? 0 : 0.04
    let duration: CFTimeInterval = isInterrupting ? 0.22 : 0.26

    attachControlsBlurFilter(radius: 0)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 1
    layer.setValue(0, forKeyPath: Self.controlsBlurKeyPath)
    CATransaction.commit()

    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      Task { @MainActor [weak self] in
        guard let self, self.controlsAnimationID == animationID else { return }
        self.contentContainer.contentFilters = []
      }
    }

    let opacityAnimation = CABasicAnimation(keyPath: "opacity")
    opacityAnimation.fromValue = fromOpacity
    opacityAnimation.toValue = Float(1)
    opacityAnimation.duration = duration
    opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if delay > 0 {
      opacityAnimation.beginTime = CACurrentMediaTime() + delay
      opacityAnimation.fillMode = .backwards
    }
    layer.add(opacityAnimation, forKey: Self.controlsOpacityAnimationKey)

    let blurAnimation = CABasicAnimation(keyPath: Self.controlsBlurKeyPath)
    blurAnimation.fromValue = fromBlur
    blurAnimation.toValue = CGFloat(0)
    blurAnimation.duration = duration
    blurAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if delay > 0 {
      blurAnimation.beginTime = CACurrentMediaTime() + delay
      blurAnimation.fillMode = .backwards
    }
    layer.add(blurAnimation, forKey: Self.controlsBlurAnimationKey)

    CATransaction.commit()
  }

  func animateControlsOut() {
    guard let layer = contentContainer.layer else { return }
    controlsAnimationID += 1

    let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
    let fromBlur = (layer.presentation()?.value(forKeyPath: Self.controlsBlurKeyPath) as? CGFloat) ?? 0

    attachControlsBlurFilter(radius: Self.controlsBlurRadius)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 0
    layer.setValue(Self.controlsBlurRadius, forKeyPath: Self.controlsBlurKeyPath)
    CATransaction.commit()

    let duration: CFTimeInterval = 0.16

    let opacityAnimation = CABasicAnimation(keyPath: "opacity")
    opacityAnimation.fromValue = fromOpacity
    opacityAnimation.toValue = Float(0)
    opacityAnimation.duration = duration
    opacityAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(opacityAnimation, forKey: Self.controlsOpacityAnimationKey)

    let blurAnimation = CABasicAnimation(keyPath: Self.controlsBlurKeyPath)
    blurAnimation.fromValue = fromBlur
    blurAnimation.toValue = Self.controlsBlurRadius
    blurAnimation.duration = duration
    blurAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(blurAnimation, forKey: Self.controlsBlurAnimationKey)
  }

  func resetControlsAnimation() {
    controlsAnimationID += 1
    guard let layer = contentContainer.layer else { return }
    layer.removeAnimation(forKey: Self.controlsOpacityAnimationKey)
    layer.removeAnimation(forKey: Self.controlsBlurAnimationKey)
    contentContainer.contentFilters = []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = 1
    CATransaction.commit()
  }

  // MARK: Private

  private static let controlsBlurFilterName = "controlsBlur"
  private static let controlsBlurKeyPath = "filters.controlsBlur.inputRadius"
  private static let controlsBlurAnimationKey = "controlsBlur"
  private static let controlsOpacityAnimationKey = "controlsOpacity"
  private static let controlsBlurRadius: CGFloat = 6

  private let store: StoreOf<ControlsFeature>

  private let container: NSView = {
    let view = ControlsContainerView()
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()

  private let contentContainer: NSView = {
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

  private func attachControlsBlurFilter(radius: CGFloat) {
    if let existing = contentContainer.contentFilters.first(where: { $0.name == Self.controlsBlurFilterName }) {
      existing.setValue(radius, forKey: kCIInputRadiusKey)
      return
    }
    guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return }
    blurFilter.name = Self.controlsBlurFilterName
    blurFilter.setDefaults()
    blurFilter.setValue(radius, forKey: kCIInputRadiusKey)
    contentContainer.contentFilters = [blurFilter]
  }

  private func observeFirstResponder() {
    guard firstResponderObservation == nil, let window = view.window else { return }
    firstResponderObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in
        self?.syncFocusFromResponder()
      }
    }
  }

  private func syncFocusFromResponder() {
    guard let slider = view.window?.firstResponder as? NSSlider else { return }
    let kind = kindsBySliderIdentifier[ObjectIdentifier(slider)]
    if kind != store.focusedKind {
      store.send(.focusChanged(kind))
    }
  }

  /// Rebuilding the rows discards the focused slider, so hand focus back to the first one.
  private func restoreFocusIfNeeded() {
    guard let window = view.window else { return }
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
        makeColumn(title: "Volume", controls: audioControls, width: columnWidth, focusedKind: focusedKind)
      )
    }

    if !audioControls.isEmpty && !displayControls.isEmpty {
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
        makeColumn(title: "Brightness", controls: displayControls, width: columnWidth, focusedKind: focusedKind)
      )
    }

    return true
  }

  private func makeEmptyState(width: CGFloat) -> NSView {
    let label = NSTextField(labelWithString: "No Controls Available")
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
      headerLabel.trailingAnchor.constraint(lessThanOrEqualTo: headerContainer.trailingAnchor, constant: -.ROW_HORIZONTAL_PADDING),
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
  ControlsViewController(
    store: Store(
      initialState: ControlsFeature.State(
        controls: [
          DeviceControl(kind: .audioOutput(1), deviceName: "Studio Display Speakers", currentValue: 0.65),
          DeviceControl(kind: .audioOutput(2), deviceName: "MacBook Pro Speakers", currentValue: 0.25, isMuted: true),
          DeviceControl(kind: .display(10), deviceName: "Studio Display", currentValue: 0.55),
          DeviceControl(kind: .display(20), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ],
      )
    ) {
      ControlsFeature()
    }
  )
}

#Preview("Asymmetric (3 Audio, 1 Display)") {
  ControlsViewController(
    store: Store(
      initialState: ControlsFeature.State(
        controls: [
          DeviceControl(kind: .audioOutput(1), deviceName: "AirPods Pro", currentValue: 0.72),
          DeviceControl(kind: .audioOutput(2), deviceName: "Studio Display Speakers", currentValue: 0.45),
          DeviceControl(kind: .audioOutput(3), deviceName: "MacBook Pro Speakers", currentValue: 0.15, isMuted: true),
          DeviceControl(kind: .display(10), deviceName: "Built-in Retina Display", currentValue: 0.8),
        ],
      )
    ) {
      ControlsFeature()
    }
  )
}
