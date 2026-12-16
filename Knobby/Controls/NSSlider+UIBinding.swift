import AppKit
import ComposableArchitecture

// MARK: - UIBinding + Get/Set

extension UIBinding {
  init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
    self = UIBindable(ClosureBindingBox(get: get, set: set)).value
  }
}

// MARK: - ClosureBindingBox

private final class ClosureBindingBox<Value>: Observable {
  let get: () -> Value
  let set: (Value) -> Void

  init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
    self.get = get
    self.set = set
  }

  var value: Value {
    get { get() }
    set { set(newValue) }
  }
}

// MARK: - NSSlider + UIBinding

extension NSSlider {
  /// Two-way binds `floatValue` to a `UIBinding<Float>` using `SwiftNavigation`'s `observe`.
  func bind(value: UIBinding<Float>) -> ObserveToken {
    let proxy = SliderBindingProxy(slider: self, binding: value)
    objc_setAssociatedObject(self, &SliderBindingProxy.associatedKey, proxy, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    target = proxy
    action = #selector(SliderBindingProxy.sliderDidChange(_:))

    return observe { [weak self] in
      guard let self else { return }
      let newValue = value.wrappedValue
      if self.floatValue != newValue {
        self.floatValue = newValue
      }
    }
  }
}

// MARK: - SliderBindingProxy

private final class SliderBindingProxy: NSObject {
  nonisolated(unsafe) static var associatedKey: UInt8 = 0

  weak var slider: NSSlider?
  let binding: UIBinding<Float>

  init(slider: NSSlider, binding: UIBinding<Float>) {
    self.slider = slider
    self.binding = binding
  }

  @objc
  func sliderDidChange(_ sender: NSSlider) {
    if sender.window?.firstResponder !== sender {
      sender.window?.makeFirstResponder(sender)
    }
    binding.wrappedValue = sender.floatValue
  }
}
