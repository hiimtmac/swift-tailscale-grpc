// swift-tools-version: 6.4
import PackageDescription

let package = Package(
	name: "GRPCCodeGeneration",
	platforms: [.macOS(.v27), .iOS(.v27), .tvOS(.v27), .watchOS(.v27), .visionOS(.v27)],
	dependencies: [
		.package(url: "https://github.com/grpc/grpc-swift-2.git", exact: "2.4.4"),
		.package(url: "https://github.com/apple/swift-collections.git", exact: "1.7.6"),
	],
	targets: [
		.executableTarget(
			name: "Generate",
			dependencies: [.product(name: "GRPCCodeGen", package: "grpc-swift-2")],
			swiftSettings: [
				.strictMemorySafety(), .enableExperimentalFeature("Lifetimes"),
				.enableUpcomingFeature("ExistentialAny"), .enableUpcomingFeature("InternalImportsByDefault"),
				.enableUpcomingFeature("MemberImportVisibility"), .enableUpcomingFeature("ImmutableWeakCaptures"),
				.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
				.enableUpcomingFeature("InferIsolatedConformances"),
			]
		)
	],
	swiftLanguageModes: [.v6]
)
