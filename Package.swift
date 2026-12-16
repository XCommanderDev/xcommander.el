// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "xcmdr",
  platforms: [
    .macOS(.v15)
  ],
  products: [
    .executable(name: "xcmdr", targets: ["xcmdr"])
  ],
  dependencies: [
    .package(url: "https://github.com/tuist/XcodeProj.git", from: "9.17.0"),
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.0"),
  ],
  targets: [
    .target(
      name: "XcmdrCore",
      dependencies: [
        .product(name: "XcodeProj", package: "XcodeProj")
      ]
    ),
    .executableTarget(
      name: "xcmdr",
      dependencies: [
        "XcmdrCore",
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ]
    ),
    .testTarget(
      name: "XcmdrCoreTests",
      dependencies: ["XcmdrCore"]
    ),
  ]
)
