// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AurelixCore",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "AurelixShared", targets: ["AurelixShared"]),
        .library(name: "MihomoCore", targets: ["MihomoCore"]),
        .library(name: "SystemProxyCore", targets: ["SystemProxyCore"]),
        .library(name: "AurelixService", targets: ["AurelixService"]),
        .library(name: "PrivilegedHelperClient", targets: ["PrivilegedHelperClient"]),
        .library(name: "AppState", targets: ["AppState"]),
    ],
    targets: [
        .target(
            name: "AurelixShared"
        ),
        .target(
            name: "MihomoCore",
            dependencies: ["AurelixShared"]
        ),
        .target(
            name: "SystemProxyCore",
            dependencies: ["AurelixShared"]
        ),
        .target(
            name: "AurelixService",
            dependencies: ["AurelixShared", "MihomoCore"]
        ),
        .target(
            name: "PrivilegedHelperClient",
            dependencies: ["AurelixShared"]
        ),
        .target(
            name: "AppState",
            dependencies: ["AurelixShared", "MihomoCore", "SystemProxyCore", "AurelixService", "PrivilegedHelperClient"]
        ),
        .testTarget(
            name: "MihomoCoreTests",
            dependencies: ["MihomoCore", "AurelixShared"]
        ),
        .testTarget(
            name: "SystemProxyCoreTests",
            dependencies: ["SystemProxyCore", "AurelixShared"]
        ),
        .testTarget(
            name: "AurelixServiceTests",
            dependencies: ["AurelixService", "MihomoCore", "AurelixShared"]
        ),
        .testTarget(
            name: "PrivilegedHelperClientTests",
            dependencies: ["PrivilegedHelperClient", "AurelixShared"]
        ),
        .testTarget(
            name: "AppStateTests",
            dependencies: ["AppState", "AurelixService", "AurelixShared"]
        ),
    ]
)
