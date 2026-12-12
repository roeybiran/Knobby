import AppKit
import Carbon
import CoreImage
import Foundation
import Observation

final class HUDViewController: NSViewController {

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
    guard let kind = visibleControlKinds.first else { return nil }
    return rowsByKind[kind]?.slider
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

    NSLayoutConstraint.activate(
      [
        contentContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        contentContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        contentContainer.topAnchor.constraint(equalTo: container.topAnchor),
        contentContainer.bottomAnchor.constraint(equalTo: container.bottomAnchor),

        columnsStack.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
        columnsStack.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
        columnsStack.topAnchor.constraint(equalTo: contentContainer.topAnchor),
        columnsStack.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

        menuButton.topAnchor.constraint(equalTo: contentContainer.topAnchor, constant: 12),
        menuButton.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -14),
        menuButton.widthAnchor.constraint(equalToConstant: 24),
        menuButton.heightAnchor.constraint(equalToConstant: 24),

        container.topAnchor.constraint(equalTo: view.topAnchor),
        container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      ]
    )

    render(controls: model.controls)

    observationTask = Task { [weak self, model] in
      let observations = Observations<[DeviceControl], Never> {
        model.controls
      }

      for await change in observations {
        guard let self else { return }
        render(controls: change)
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
  func showGeneralMenu(_ sender: NSButton) {
    let menu = NSMenu.general()
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
  }

  override func cancelOperation(_: Any?) {
    onDismiss()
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

  private let model: Model
  private let onDismiss: () -> Void

  private let container: NSView = {
    let view = HUDContainerView()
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

  private var rowsByKind = [DeviceControl.Kind: ControlRowView]()
  private var kindsBySliderIdentifier = [ObjectIdentifier: DeviceControl.Kind]()
  private var visibleControlKinds = [DeviceControl.Kind]()
  private var observationTask: Task<Void, Never>?
  private var firstResponderObservation: NSKeyValueObservation?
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

  private var focusedKind: DeviceControl.Kind? {
    guard let slider = (view.window?.firstResponder as? NSSlider) ?? firstSlider else { return nil }
    return kindsBySliderIdentifier[ObjectIdentifier(slider)]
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
    for control in model.controls {
      rowsByKind[control.id]?.configure(control: control, isFocused: control.id == activeKind)
    }
  }

  private func render(controls: [DeviceControl]) {
    let activeKind = focusedKind
    for control in controls {
      rowsByKind[control.id]?.configure(control: control, isFocused: control.id == activeKind)
    }

    let controlKinds = controls.map(\.id)
    guard controlKinds != visibleControlKinds else { return }

    visibleControlKinds = controlKinds
    kindsBySliderIdentifier.removeAll()
    rowsByKind.removeAll()

    for arrangedSubview in columnsStack.arrangedSubviews {
      columnsStack.removeArrangedSubview(arrangedSubview)
      arrangedSubview.removeFromSuperview()
    }

    let audioControls = controls.filter(\.isAudio)
    let displayControls = controls.filter { !$0.isAudio }

    let columnWidth: CGFloat = .knobbyWidth - 20
    let focusedTarget = activeKind ?? controls.first?.id

    if !audioControls.isEmpty {
      columnsStack.addArrangedSubview(
        makeColumn(controls: audioControls, width: columnWidth, focusedKind: focusedTarget)
      )
    }

    if !audioControls.isEmpty && !displayControls.isEmpty {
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

    if !displayControls.isEmpty {
      columnsStack.addArrangedSubview(
        makeColumn(controls: displayControls, width: columnWidth, focusedKind: focusedTarget)
      )
    }
  }

  private func makeColumn(
    controls: [DeviceControl],
    width: CGFloat,
    focusedKind: DeviceControl.Kind?,
  ) -> NSStackView {
    let column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    column.translatesAutoresizingMaskIntoConstraints = false

    for control in controls {
      let row = ControlRowView(
        control: control,
        width: width,
        onSliderChange: { [weak self] value in
          self?.model.setValue(kind: control.id, value: value)
        },
        onMuteTap: { [weak self] in
          self?.model.toggleMute(control.id)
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
  HUDViewController(model: model)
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
  HUDViewController(model: model)
}
