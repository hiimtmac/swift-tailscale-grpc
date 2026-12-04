// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOPosix
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
@_spi(TestSupport) import TailscaleTestSupport
import Testing

@Suite("gRPC over userspace TCP", .timeLimit(.minutes(1)))
struct RPCTests {
	@Test(
		"Ordinary gRPC unary calls preserve metadata, trailers, peer context and shutdown",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason),
		arguments: [false, true]
	)

	func unary(ipv6: Bool) async throws(any Error) {
		let loops = MultiThreadedEventLoopGroup(numberOfThreads: 1)
		do {
			try await BridgeNodeFixture.withNode { node in
				let address = if ipv6 { try await node.ipv6Address() } else { try await node.ipv4Address() }
				let endpoint = SocketEndpoint(address: address, port: 8098)
				let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
				defer { signal.finish() }
				let transport = TailnetServerTransport(
					node: node,
					at: endpoint,
					on: loops,
					onListening: { _ in signal.yield(()) }
				)
				let server = GRPCServer(transport: transport, services: [EchoService()])
				try await withThrowingTaskGroup(of: Void.self) { group in
					defer { group.cancelAll() }
					group.addTask { try await server.serve() }
					var readiness = ready.makeAsyncIterator()
					#expect(await readiness.next() != nil)
					try await node.withGRPCClient(to: endpoint, on: loops) { client in
						let count = try await client.unary(
							request: ClientRequest(
								message: 17,
								metadata: ["test": "request", "expected-authority": .string(endpoint.description)]
							),
							descriptor: EchoService.echo,
							serializer: CountCodec(),
							deserializer: CountCodec(),
							options: .defaults
						) { response in
							#expect(Array(response.metadata["test"]) == [.string("response")])
							#expect(Array(response.trailingMetadata["test"]) == [.string("trailer")])
							return try response.message
						}
						#expect(count == 17)
					}
					server.beginGracefulShutdown()
					try await group.waitForAll()
				}
				try await node.withTCPListener(at: endpoint) { _ in }
			}
		} catch {
			do { try await loops.shutdownGracefully() } catch {
				Issue.record(error)
			}
			throw error
		}
		try await loops.shutdownGracefully()
	}
}
