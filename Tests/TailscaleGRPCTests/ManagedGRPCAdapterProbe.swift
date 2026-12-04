// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import NIOCore
import NIOPosix
import NIOSSL
import Tailscale
import TailscaleGRPC
@_spi(AdapterSupport) import TailscaleHTTPS
@_spi(AdapterSupport) import TailscaleNIO
@_spi(TestSupport) import TailscaleTestSupport
import Testing

enum ManagedGRPCAdapterProbe {
	/// Exercise the real server transport with an independent TLS/HTTP2 peer.
	/// No scoped gRPC client or provider-state execution exception is involved.
	static func verify(
		manager: ManagedCertificate,
		root: NIOSSLCertificate,
		expected: NIOSSLCertificate,
		renew: @escaping @Sendable () async throws(any Error) -> NIOSSLCertificate
	) async throws(any Error) {
		let loops = MultiThreadedEventLoopGroup.singleton
		var configuration = TLSConfiguration.makeClientConfiguration()
		configuration.trustRoots = .certificates([root])
		configuration.applicationProtocols = ["h2"]
		let context = try NIOSSLContext(configuration: configuration)
		try await BridgeNodeFixture.withNode { node in
			let endpoint = try await SocketEndpoint(address: node.ipv4Address(), port: 8099)
			let (ready, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
			defer { signal.finish() }
			let server = GRPCServer(
				transport: TailnetServerTransport(
					node: node,
					at: endpoint,
					on: loops,
					transportSecurity: .managed(manager),
					onListening: { _ in signal.yield(()) }
				),
				services: []
			)
			try await withThrowingTaskGroup(of: Void.self) { group in
				defer { group.cancelAll() }
				group.addTask { try await server.serve() }
				var readiness = ready.makeAsyncIterator()
				_ = try #require(await readiness.next())
				var nextExpected = expected
				for generation in 0..<2 {
					let expected = nextExpected
					try await node.withTCPConnection(to: endpoint) { stream in
						try await TCPChannelBridge().withChannel(
							stream: stream,
							on: loops.next(),
							setup: { channel in
								channel.eventLoop.makeCompletedFuture {
									let drain = TLSShutdownDrain(eventLoop: channel.eventLoop)
									try channel.pipeline.syncOperations.addHandlers(
										drain,
										NIOSSLClientHandler(context: context, serverHostname: "node.ts.net"),
										TLSShutdownObserver(drain: drain)
									)
									return try NIOAsyncChannel<ByteBuffer, ByteBuffer>(
										wrappingChannelSynchronously: channel
									)
								}
							},
							body: { connection in
								try await connection.executeThenClose { inbound, outbound in
									var preface = ByteBuffer(string: "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n")
									preface.writeBytes([0, 0, 0, 4, 0, 0, 0, 0, 0])
									try await outbound.write(preface)
									try await connection.channel.flushAndWaitForWrites()
									var header = ByteBuffer()
									for try await bytes in inbound {
										header.writeImmutableBuffer(bytes)
										if header.readableBytes >= 9 { break }
									}
									#expect(
										header.getInteger(at: 3, as: UInt8.self) == 4,
										"Server must send HTTP/2 SETTINGS"
									)
									let peer = try await connection.channel.eventLoop.submit {
										try connection.channel.pipeline.syncOperations.handler(
											type: NIOSSLClientHandler.self
										).peerCertificate
									}.get()
									#expect(peer == expected)
								}
							}
						)
					}
					if generation == 0 { nextExpected = try await renew() }
				}
				server.beginGracefulShutdown()
				try await group.waitForAll()
			}
		}
	}
}
