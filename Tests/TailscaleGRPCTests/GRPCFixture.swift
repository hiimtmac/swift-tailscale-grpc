// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOPosix
import NIOSSL
import ServiceLifecycle
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
@_spi(AdapterSupport) import TailscaleHTTPS
import TailscaleServiceLifecycle
@_spi(TestSupport) import TailscaleTestSupport
import Testing

enum GRPCFixture {
	static func withServer(
		tls: NIOSSLContext? = nil,
		services: [any RegistrableRPCService] = [EchoService()],
		cancelServer: Bool = false,
		composed: Bool = false,
		hostname: String? = nil,
		body:
			@escaping @Sendable (
				TailscaleNode, SocketEndpoint, any EventLoopGroup, GRPCServer<TailnetServerTransport>
			) async throws(any Error) -> Void
	) async throws(any Error) {
		let loops = MultiThreadedEventLoopGroup(numberOfThreads: 1)
		do {
			try await BridgeNodeFixture.withNode(hostname: hostname) { node in
				let endpoint = try await SocketEndpoint(address: node.ipv4Address(), port: 8098)
				let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
				defer { signal.finish() }
				var http2 = HTTP2ServerTransport.Config.HTTP2.defaults
				http2.targetWindowSize = 65_535
				http2.maxConcurrentStreams = 16
				let transport = TailnetServerTransport(
					node: node,
					at: endpoint,
					on: loops,
					configuration: .init(http2: http2),
					transportSecurity: tls.map { .custom($0) } ?? .plaintext,
					onListening: { _ in signal.yield(()) }
				)
				let server = GRPCServer(transport: transport, services: services)
				if composed {
					let serving = ClosureService {
						try await withGracefulShutdownHandler {
							try await server.serve()
						} onGracefulShutdown: {
							server.beginGracefulShutdown()
						}
					}
					let requests = ClosureService {
						try await cancelWhenGracefulShutdown {
							var readiness = ready.makeAsyncIterator()
							_ = try #require(await readiness.next())
							try await body(node, endpoint, loops, server)
						}
					}
					try await ServiceGroup.runUntilComplete(services: [serving, requests])
					await #expect(throws: SocketScopeError<Never>.operation(.connectionReset)) {
						try await node.withTCPConnection(to: endpoint) { _ in }
					}
					try await node.withTCPListener(at: endpoint) { _ in }
					#expect(try await loops.next().submit { 42 }.get() == 42)
					return
				}
				try await withThrowingTaskGroup(of: Void.self) { group in
					defer { group.cancelAll() }
					group.addTask { try await server.serve() }
					var readiness = ready.makeAsyncIterator()
					#expect(await readiness.next() != nil)
					try await body(node, endpoint, loops, server)
					if cancelServer { group.cancelAll() } else { server.beginGracefulShutdown() }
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
