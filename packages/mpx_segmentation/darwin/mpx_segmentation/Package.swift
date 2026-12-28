// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "mpx_segmentation",
    platforms: [
        // The set's floor (spec, minimum versions).
        .iOS("15.0"),
        .macOS("12.0"),
    ],
    products: [
        .library(name: "mpx-segmentation", targets: ["mpx_segmentation"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "mpx_segmentation",
            dependencies: [],
            resources: []
        )
    ]
)
