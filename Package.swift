// swift-tools-version: 6.4
// swift-format-ignore-file

import PackageDescription

// Platforms whose Swift runtime ships with the OS. Their package floor is 26, so
// Apple 27 standard-library APIs come from the Compatibility substitutes.
let applePlatforms: [Platform] = [.macOS, .macCatalyst, .iOS, .tvOS, .watchOS, .visionOS]

// APPLE_26_SUBSTITUTES selects Apple 26-compatible spellings where native Swift 6.4
// code needs Apple 27; other platforms compile the native code unchanged.
let languageSettings: [SwiftSetting] = [
	.strictMemorySafety(),
	.enableExperimentalFeature("Lifetimes"),
	.enableUpcomingFeature("ExistentialAny"),
	.enableUpcomingFeature("InternalImportsByDefault"),
	.enableUpcomingFeature("MemberImportVisibility"),
	.enableUpcomingFeature("ImmutableWeakCaptures"),
	.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
	.enableUpcomingFeature("InferIsolatedConformances"),
	.define("APPLE_26_SUBSTITUTES", .when(platforms: applePlatforms)),
]

// Sibling swift-tailscale packages resolve from GitHub. The monorepo sets
// TAILSCALE_LOCAL_DEPS to build their working copies instead.
extension Package.Dependency {
	static func sibling(_ name: String) -> Package.Dependency {
		Context.environment["TAILSCALE_LOCAL_DEPS"] == nil
			? .package(url: "https://github.com/hiimtmac/\(name).git", branch: "main")
			: .package(path: "../\(name)")
	}
}

let package = Package(
	name: "swift-tailscale-grpc",
	platforms: [
		.macOS(.v26),
		.iOS(.v26),
		.tvOS(.v26),
		.watchOS(.v26),
		.visionOS(.v26),
	],
	products: [
		.library(name: "TailscaleGRPC", targets: ["TailscaleGRPC"])
	],
	dependencies: [
		.sibling("swift-tailscale"),
		.sibling("swift-tailscale-service-lifecycle"),
		.package(url: "https://github.com/apple/swift-docc-plugin.git", from: "1.4.3"),
		.package(url: "https://github.com/grpc/grpc-swift-2.git", from: "2.4.1"),
		.package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", from: "2.12.0"),
		.package(url: "https://github.com/apple/swift-collections.git", from: "1.7.5"),
		.package(url: "https://github.com/apple/swift-log.git", from: "1.14.0"),
		.package(url: "https://github.com/apple/swift-nio.git", from: "2.106.0"),
		.package(url: "https://github.com/apple/swift-nio-http2.git", from: "1.46.0"),
		.package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.37.6"),
		.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.10.0"),
	],
	targets: [
		.target(
			name: "TailscaleGRPC",
			dependencies: [
				.product(name: "DequeModule", package: "swift-collections"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCNIOTransportHTTP2Posix", package: "grpc-swift-nio-transport"),
				.product(name: "Logging", package: "swift-log"),
				.product(name: "NIOCore", package: "swift-nio"),
				.product(name: "NIOHPACK", package: "swift-nio-http2"),
				.product(name: "NIOHTTP2", package: "swift-nio-http2"),
				.product(name: "NIOSSL", package: "swift-nio-ssl"),
				.product(name: "NIOTLS", package: "swift-nio"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleHTTPS", package: "swift-tailscale"),
				.product(name: "TailscaleNIO", package: "swift-tailscale"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailscaleGRPCTests",
			dependencies: [
				.target(name: "TailscaleGRPC"),
				.product(name: "NIOEmbedded", package: "swift-nio"),
				.product(name: "NIOPosix", package: "swift-nio"),
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleHTTPS", package: "swift-tailscale"),
				.product(name: "TailscaleNIO", package: "swift-tailscale"),
				.product(name: "TailscaleServiceLifecycle", package: "swift-tailscale-service-lifecycle"),
				.product(name: "_TailscaleTestSupport", package: "swift-tailscale"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCNIOTransportHTTP2Posix", package: "grpc-swift-nio-transport"),
				.product(name: "NIOCore", package: "swift-nio"),
				.product(name: "NIOHPACK", package: "swift-nio-http2"),
				.product(name: "NIOHTTP2", package: "swift-nio-http2"),
				.product(name: "NIOSSL", package: "swift-nio-ssl"),
				.product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
			],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
