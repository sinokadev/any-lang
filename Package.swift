// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnyLang",
    products: [
        .executable(name: "any-lang", targets: ["AnyLang"])
    ],
    targets: [
        .executableTarget(
            name: "AnyLang",
            path: "Sources/AnyLang"
        )
    ]
)
