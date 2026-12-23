// swift-tools-version: 6.3

import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.macOS("15.7")],
  products: [
    .library(
      name: "Core",
      targets: ["Core"],
    )
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-clocks", from: "1.0.4"),
    .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.0.0"),
    .package(url: "https://github.com/roeybiran/RBKit", from: "0.10.7"),
    .package(url: "https://github.com/roeybiran/rb-swiftlint", from: "1.0.1"),
  ],
  targets: [
    .target(
      name: "Core",
      dependencies: [
        .product(name: "Clocks", package: "swift-clocks"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
        .product(name: "RBKit", package: "RBKit"),
      ],
      linkerSettings: [
        .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "DisplayServices"])
      ],
      plugins: [.plugin(name: "RBLint", package: "rb-swiftlint")],
    ),
    .testTarget(
      name: "CoreTests",
      dependencies: [
        "Core",
        .product(name: "Clocks", package: "swift-clocks"),
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
        .product(name: "RBKit", package: "RBKit"),
      ],
      plugins: [.plugin(name: "RBLint", package: "rb-swiftlint")],
    ),
  ],
  swiftLanguageModes: [.v6],
)

for target in package.targets {
  var settings = target.swiftSettings ?? []
  settings.append(contentsOf: [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
  ])
  target.swiftSettings = settings
}
