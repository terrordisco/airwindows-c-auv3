// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AirwindowsUI",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AirwindowsUI",
            targets: ["AirwindowsUI"]
        )
    ],
    targets: [
        .target(
            name: "AirwindowsUI"
        ),
        // Plain arithmetic only (no views). The package uses UIKit colours
        // and so does not build for the Mac; run these on a simulator, from
        // this folder: xcodebuild test -scheme AirwindowsUI -destination
        // 'platform=iOS Simulator,name=<an installed iPad>'.
        .testTarget(
            name: "AirwindowsUITests",
            dependencies: ["AirwindowsUI"]
        )
    ]
)
