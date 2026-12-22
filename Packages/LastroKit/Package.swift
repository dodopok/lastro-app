// swift-tools-version: 6.0
// Domínio do Lastro: modelos, dinheiro e contas do mês. Sem UIKit/SwiftUI,
// para rodar os testes rápido (e no Linux, se precisar).
import PackageDescription

let package = Package(
    name: "LastroKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "LastroKit", targets: ["LastroKit"]),
    ],
    targets: [
        .target(name: "LastroKit"),
        .testTarget(name: "LastroKitTests", dependencies: ["LastroKit"], exclude: ["golden.json"]),
    ]
)
