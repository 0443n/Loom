// swift-tools-version:5.9
import PackageDescription

let library = Context.environment["LOOM_HOST_LIBRARY"] ?? Context.packageDirectory + "/../gpui/target/release"

#if os(Windows)
let rpaths: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "/STACK:8388608"])]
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

let package = Package(
    name: "LoomDesktop",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LoomDesktop", targets: ["LoomDesktop"])],
    dependencies: [.package(name: "Loom", path: "../..")],
    targets: [
        .target(name: "CLoomHost"),
        .executableTarget(
            name: "LoomDesktop",
            dependencies: ["CLoomHost", .product(name: "LoomCore", package: "Loom"), .product(name: "LoomCompiler", package: "Loom")],
            swiftSettings: Context.environment["LOOM_HOST_CAPTURE"] == "0" ? [] : [.define("LOOM_CAPTURE")],
            linkerSettings: [.unsafeFlags(["-L", library]), .linkedLibrary("loom_gpui")] + rpaths
        ),
    ]
)
