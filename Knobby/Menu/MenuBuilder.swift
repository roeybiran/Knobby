import AppKit

@resultBuilder
enum MenuBuilder {
  static func buildBlock(_ components: [NSMenuItem]...) -> [NSMenuItem] {
    components.flatMap { $0 }
  }

  static func buildExpression(_ expression: NSMenuItem) -> [NSMenuItem] {
    [expression]
  }

  static func buildExpression(_ expression: [NSMenuItem]) -> [NSMenuItem] {
    expression
  }
}
