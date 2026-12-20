// swift-tools-version: 5.9
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "ChibbyCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "ChibbyCore", targets: ["ChibbyCore"]),
    ],
    targets: [
        .target(name: "ChibbyCore"),
        .testTarget(name: "ChibbyCoreTests", dependencies: ["ChibbyCore"]),
    ]
)
