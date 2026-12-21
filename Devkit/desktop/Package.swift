// swift-tools-version:5.9
import PackageDescription

let library = Context.environment["LOOM_HOST_LIBRARY"] ?? Context.packageDirectory + "/../gpui/target/release"

#if os(Windows)
let rpaths: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "/STACK:8388608", "-Xlinker", "/MANIFEST:EMBED", "-Xlinker", "/MANIFESTUAC:NO", "-Xlinker", "/MANIFESTINPUT:" + Context.packageDirectory + "/windows/LoomDesktop.exe.manifest"])]
#elseif os(macOS)
let rpaths: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"]),
    .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", library], .when(configuration: .debug)),
]
#else
let rpaths: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-rpath=$ORIGIN"]),
    .unsafeFlags(["-Xlinker", "-rpath=" + library], .when(configuration: .debug)),
]
#endif

let hostLink: [LinkerSetting] = [.unsafeFlags(["-L", library]), .linkedLibrary("loom_gpui")] + rpaths

let package = Package(
    name: "LoomDesktop",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LoomDesktop", targets: ["LoomDesktop"])],
    dependencies: [.package(name: "Loom", path: "../..")],
    targets: [
        .target(name: "CLoomHost"),
        .target(name: "WindowsClipboard", dependencies: ["CLoomHost"], linkerSettings: hostLink),
        .testTarget(name: "WindowsClipboardTests", dependencies: ["WindowsClipboard"]),
        .executableTarget(
            name: "LoomDesktop",
            dependencies: ["CLoomHost", .product(name: "LoomCore", package: "Loom"), .product(name: "LoomCompiler", package: "Loom")],
            swiftSettings: Context.environment["LOOM_HOST_CAPTURE"] == "0" ? [] : [.define("LOOM_CAPTURE")],
            linkerSettings: hostLink
        ),
    ]
)

if let rust = Context.environment["LOOM_ANDROID"] {
    package.products = [.library(name: "LoomAndroid", type: .dynamic, targets: ["LoomAndroid"])]
    package.targets = [
        .target(name: "CLoomHost"),
        .target(
            name: "LoomAndroid",
            dependencies: ["CLoomHost", .product(name: "LoomCore", package: "Loom"), .product(name: "LoomCompiler", package: "Loom")],
            path: "Sources/LoomDesktop",
            exclude: ["main.swift"],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "ANativeActivity_onCreate", rust]),
                .linkedLibrary("android"), .linkedLibrary("log"), .linkedLibrary("dl"), .linkedLibrary("m")
            ]
        )
    ]
}
