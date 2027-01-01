// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FastTranslate",
    platforms: [.macOS("13.3")],
    targets: [
        .binaryTarget(
            name: "WhisperFramework",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.2/whisper-v1.9.2-xcframework.zip",
            checksum: "af74fed13ea7f2d5ca2a39d9f58ec177713fafd7cab63aef4e27b79f3ceca80b"
        ),
        .executableTarget(
            name: "FastTranslate",
            dependencies: ["WhisperFramework"],
            path: "Sources/FastTranslate",
            linkerSettings: [
                // SwiftPM places the debug framework next to the executable. Release bundles use Contents/Frameworks.
                // SwiftPM 把调试框架放在可执行文件旁，发行包使用 Contents/Frameworks。
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"], .when(configuration: .debug))
            ]
        ),
        .testTarget(name: "FastTranslateTests", dependencies: ["FastTranslate"])
    ]
)
