// swift-tools-version: 6.4

import PackageDescription

// Sibling swift-tailscale packages resolve from GitHub. The monorepo sets
// TAILSCALE_LOCAL_DEPS to build their working copies instead.
extension Package.Dependency {
	static func sibling(_ name: String) -> Package.Dependency {
		Context.environment["TAILSCALE_LOCAL_DEPS"] == nil
			? .package(url: "https://github.com/hiimtmac/\(name).git", branch: "main")
			: .package(path: "../../../\(name)")
	}
}

let settings: [SwiftSetting] = [
	.strictMemorySafety(),
	.enableExperimentalFeature("Lifetimes"),
	.enableUpcomingFeature("ExistentialAny"),
	.enableUpcomingFeature("InternalImportsByDefault"),
	.enableUpcomingFeature("MemberImportVisibility"),
	.enableUpcomingFeature("ImmutableWeakCaptures"),
	.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
	.enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
	name: "TailscaleApplicationIntegrationProofs",
	platforms: [.macOS(.v27), .iOS(.v27), .tvOS(.v27), .watchOS(.v27), .visionOS(.v27)],
	dependencies: [
		.sibling("swift-tailscale"),
		.package(url: "https://github.com/grpc/grpc-swift-2.git", exact: "2.4.4"),
		.package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", exact: "2.13.1"),
		.package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.0"),
	],
	targets: [
		.testTarget(
			name: "FrameworkBoundaryTests",
			dependencies: [
				.product(name: "_TailscaleTestSupport", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleNIO", package: "swift-tailscale"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCNIOTransportHTTP2Posix", package: "grpc-swift-nio-transport"),
				.product(name: "NIOCore", package: "swift-nio"),
				.product(name: "NIOEmbedded", package: "swift-nio"),
				.product(name: "NIOPosix", package: "swift-nio"),
			],
			swiftSettings: settings + [.define("GRPC")]
		)
	],
	swiftLanguageModes: [.v6]
)
