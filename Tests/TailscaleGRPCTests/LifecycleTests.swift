// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
import NIOPosix
import Synchronization
import Tailscale
@testable import TailscaleGRPC
import TailscaleNIO
import Testing

@Suite("gRPC cancellation and ownership", .timeLimit(.minutes(1)))
struct LifecycleTests {
	@Test(
		"Cancelling an RPC leaves the connection usable",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func cancelRPC() async throws(any Error) {
		try await GRPCFixture.withServer { node, endpoint, loops, _ in
			try await node.withGRPCClient(to: endpoint, on: loops) { client in
				let (started, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
				defer { signal.finish() }
				try await withThrowingTaskGroup(of: Void.self) { calls in
					calls.addTask {
						do {
							try await client.serverStreaming(
								request: ClientRequest(message: 1),
								descriptor: EchoService.wait,
								serializer: CountCodec(),
								deserializer: CountCodec(),
								options: .defaults
							) { response in
								_ = try response.accepted.get()
								signal.yield(())
								for try await _ in response.messages {}
							}
							Issue.record("Cancelled RPC completed successfully")
						} catch is CancellationError {
							// Cooperative task cancellation is the requested outcome.
						} catch let error as RPCError {
							#expect(error.code == .cancelled)
						}
					}
					var iterator = started.makeAsyncIterator()
					#expect(await iterator.next() != nil)
					calls.cancelAll()
					try await calls.waitForAll()
				}
				let count = try await client.unary(
					request: ClientRequest(message: 9),
					descriptor: EchoService.echo,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { try $0.message }
				#expect(count == 9)
			}
		}
	}

	@Test("Graceful shutdown while startup waits for the first network map ends serve without listening")
	func shutdownDuringStartup() async throws(any Error) {
		let loops = MultiThreadedEventLoopGroup(numberOfThreads: 1)
		do {
			// A node that never runs holds back its first network map.
			let node = try TailscaleNode()
			let listening = Mutex(false)
			let transport = TailnetServerTransport(
				node: node,
				at: SocketEndpoint(address: try IPAddress("100.64.0.1"), port: 8098),
				on: loops,
				onListening: { _ in listening.withLock { $0 = true } }
			)
			let server = GRPCServer(transport: transport, services: [])
			try await withThrowingTaskGroup(of: Void.self) { group in
				group.addTask { try await server.serve() }
				while !transport.startupPending { try await Task.sleep(for: .milliseconds(1)) }
				// Not cancelling the server task: graceful shutdown alone must end startup.
				server.beginGracefulShutdown()
				try await group.waitForAll()
			}
			#expect(!listening.withLock { $0 })
		} catch {
			try? await loops.shutdownGracefully()
			throw error
		}
		try await loops.shutdownGracefully()
	}

	@Test(
		"Graceful server shutdown lets an existing bidirectional RPC finish",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func graceful() async throws(any Error) {
		try await GRPCFixture.withServer(composed: true) { node, endpoint, loops, server in
			let verified = Mutex(false)
			do throws(SocketScopeError<ChannelBridgeFailure>) {
				try await Self.gracefulExchange(node: node, endpoint: endpoint, loops: loops, server: server) {
					verified.withLock { $0 = true }
				}
			} catch .body(.cancelled) where verified.withLock({ $0 }) {
				// runUntilComplete stops the group once the gracefully stopped
				// server returns; that can cancel this client while gRPC's own
				// client teardown is still inside the bridge, after the RPC finished.
			}
		}
	}

	private static func gracefulExchange(
		node: TailscaleNode,
		endpoint: SocketEndpoint,
		loops: any EventLoopGroup,
		server: GRPCServer<TailnetServerTransport>,
		onVerified: @Sendable () -> Void
	) async throws(SocketScopeError<ChannelBridgeFailure>) {
		try await node.withGRPCClient(to: endpoint, on: loops) { client in
			let (started, start) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
			let (finish, release) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
			defer { start.finish(); release.finish() }
			try await withThrowingTaskGroup(of: [Int].self) { calls in
				defer { calls.cancelAll() }
				calls.addTask {
					try await client.bidirectionalStreaming(
						request: StreamingClientRequest { writer in
							try await writer.write(1)
							var iterator = finish.makeAsyncIterator()
							_ = await iterator.next()
							try await writer.write(2)
						},
						descriptor: EchoService.echo,
						serializer: CountCodec(),
						deserializer: CountCodec(),
						options: .defaults
					) { response in
						var values: [Int] = []
						for try await value in response.messages {
							values.append(value)
							if values.count == 1 { start.yield(()) }
						}
						return values
					}
				}
				var iterator = started.makeAsyncIterator()
				#expect(await iterator.next() != nil)
				server.beginGracefulShutdown()
				release.yield(())
				let result = try await calls.next()
				#expect(result == [1, 2])
				if result == [1, 2] { onVerified() }
			}
		}
	}
}
