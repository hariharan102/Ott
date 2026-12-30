// swift-tools-version:5.9
import PackageDescription

// The parts of MPVKit (LGPL) the Mac and iPhone apps use, kept locally so building needs no download. See fetch.sh.
let names = ["Libcrypto", "Libssl", "gmp", "nettle", "hogweed", "gnutls", "Libunibreak", "Libfreetype", "Libfribidi", "Libharfbuzz", "Libass", "Libbluray", "Libuavs3d", "Libdovi", "MoltenVK", "Libshaderc_combined", "lcms2", "Libplacebo", "Libdav1d", "Libavcodec", "Libavdevice", "Libavformat", "Libavfilter", "Libavutil", "Libswresample", "Libswscale", "Libuchardet", "Libluajit", "Libmpv"]

let package = Package(
    name: "MPV",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "MPV", targets: ["MPV"])],
    targets: [
        .target(
            name: "MPV",
            dependencies: names.map { .init(stringLiteral: $0) },
            linkerSettings: ["AVFoundation", "CoreAudio", "AudioToolbox", "CoreVideo", "CoreFoundation", "CoreMedia", "Metal", "VideoToolbox"].map { .linkedFramework($0) }
                + ["bz2", "iconv", "expat", "resolv", "xml2", "z", "c++"].map { .linkedLibrary($0) }
        ),
    ] + names.map { .binaryTarget(name: $0, path: "Frameworks/\($0).xcframework") }
)
