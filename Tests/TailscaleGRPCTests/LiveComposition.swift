// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import NIOPosix
import PlatformFoundation
import ServiceLifecycle
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
import TailscaleServiceLifecycle
import Testing

extension GRPCFixture {
	/// Runs inside the existing Headscale/DERP fixture, from the existing
	/// sharedNode test (including its unchanged provider execution exception).
	static func liveComposition() async throws(any Error) {
		let env = ProcessInfo.processInfo.environment
		let directory = try #require(env["SWIFT_TAILSCALE_BRIDGE_DIR"])
		let control = try #require(env["SWIFT_TAILSCALE_BRIDGE_CONTROL"])
		let authFile = try #require(env["SWIFT_TAILSCALE_BRIDGE_AUTH"])
		let auth = try String(contentsOf: URL(filePath: authFile), encoding: .utf8)
		let serverNode = try TailscaleNode(
			configuration: .init(controlURL: control, hostname: "swift-grpc-server", ephemeral: true),
			authKey: auth
		)
		let clientNode = try TailscaleNode(
			configuration: .init(controlURL: control, hostname: "swift-grpc-clients", ephemeral: true),
			authKey: auth
		)
		try await MultiThreadedEventLoopGroup.withEventLoopGroup(numberOfThreads: 1) { loops in
			try await ServiceGroup.runUntilComplete(services: [
				NodeService(serverNode),
				NodeService(clientNode),
				ClosureService {
					try await cancelWhenGracefulShutdown {
						#expect(try await serverNode.authorization() == .authorized)
						#expect(try await clientNode.authorization() == .authorized)
						let endpoint = try await SocketEndpoint(address: serverNode.ipv4Address(), port: 8098)
						_ = try await clientNode.ipv4Address()
						let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
						defer { signal.finish() }
						let transport = TailnetServerTransport(node: serverNode, at: endpoint, on: loops) {
							_ in signal.yield(())
						}
						let server = GRPCServer(transport: transport, services: [GeneratedService()])
						try await ServiceGroup.runUntilComplete(services: [
							ClosureService {
								try await withGracefulShutdownHandler {
									try await server.serve()
								} onGracefulShutdown: {
									server.beginGracefulShutdown()
								}
							},
							ClosureService {
								try await cancelWhenGracefulShutdown {
									var iterator = ready.makeAsyncIterator()
									_ = try #require(await iterator.next())
									try await withThrowingTaskGroup(of: Int.self) { clients in
										for value in 1...4 {
											clients.addTask {
												try await clientNode.withGRPCClient(to: endpoint, on: loops) {
													grpc in
													try await Example_Echo.Client(wrapping: grpc).unary(
														value * 65_536
													)
												}
											}
										}
										var results: [Int] = []
										for try await result in clients { results.append(result) }
										#expect(results.sorted() == [65_536, 131_072, 196_608, 262_144])
									}
								}
							},
						])
						try await serverNode.withTCPListener(at: endpoint) { _ in }
						#expect(await serverNode.state.phase == .running)
						#expect(await clientNode.state.phase == .running)
					}
				},
			])
			#expect(await serverNode.state.phase == .stopped)
			#expect(await clientNode.state.phase == .stopped)
			#expect(await serverNode.state.failure == nil)
			#expect(await clientNode.state.failure == nil)
		}
		try "{\"shared_clients\":true,\"joined_server_shutdown\":true,\"joined_node_shutdown\":true}".write(
			toFile: directory + "/swift-grpc-composition.json",
			atomically: true,
			encoding: .utf8
		)
	}
}
