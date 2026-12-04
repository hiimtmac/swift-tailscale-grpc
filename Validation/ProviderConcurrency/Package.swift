// swift-tools-version: 6.4
import PackageDescription

let package = Package(
	name: "GRPCConcurrencyProbe",
	platforms: [.macOS(.v27)],
	dependencies: [.package(url: "https://github.com/grpc/grpc-swift-2.git", exact: "2.4.4")],
	targets: [
		.executableTarget(
			name: "GRPCConcurrencyProbe",
			dependencies: [
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCInProcessTransport", package: "grpc-swift-2"),
			],
			swiftSettings: [
				.strictMemorySafety(),
				.enableExperimentalFeature("Lifetimes"),
				.enableUpcomingFeature("ExistentialAny"),
				.enableUpcomingFeature("InternalImportsByDefault"),
				.enableUpcomingFeature("MemberImportVisibility"),
				.enableUpcomingFeature("ImmutableWeakCaptures"),
				.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
				.enableUpcomingFeature("InferIsolatedConformances"),
			]
		)
	],
	swiftLanguageModes: [.v6]
)
