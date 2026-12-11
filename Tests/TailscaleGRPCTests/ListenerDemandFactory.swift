// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
@testable import TailscaleGRPC
import Testing

struct ListenerDemandFactory: HTTP2ServerTransport.ListenerFactory {
	let loop: NIOAsyncTestingEventLoop
	let stopWhilePaused: Bool
	var eventLoopGroup: any EventLoopGroup { loop }

	func makeListeningChannel(
		listenerConfigurator: HTTP2ServerTransport.ListenerConfigurator,
		connectionConfigurator: HTTP2ServerTransport.ConnectionConfigurator
	) async throws(any Error) -> NIOAsyncChannel<ListenerChannel.Connection, Never> {
		// Settle the provider's quiescing-helper lifetime independently of the
		// demand probe, which deliberately reuses one connection as queue input.
		let providerListener = NIOAsyncTestingChannel(loop: loop)
		try await loop.flatSubmit { listenerConfigurator.configure(channel: providerListener) }.get()
		let listener = try ListenerChannel(on: loop, address: SocketAddress(ipAddress: "100.64.0.1", port: 443))
		let probe = ListenerReadProbe()
		let inbound = try await loop.submit {
			try listener.pipeline.syncOperations.addHandler(probe)
			return try listener.configure()
		}.get()
		let channel = NIOAsyncTestingChannel(loop: loop)
		let connection = try await loop.flatSubmit {
			connectionConfigurator.configure(channel: channel, tls: .none)
		}.get()
		try await loop.submit { try EstablishmentCleanup.install(on: channel) }.get()
		// Reusing one configured connection isolates listener demand from the
		// protocol lifecycle. A real worker has at most one publication waiting.
		try await loop.submit {
			for _ in 0..<24 {
				listener.publish(connection, channel: channel).whenComplete { result in
					probe.completed(result)
				}
			}
		}.get()
		#expect(probe.count == 10)
		#expect(probe.completedCount == 10)
		if stopWhilePaused {
			await listener.stop()
		}
		try await inbound.executeThenClose { stream in
			var iterator = stream.makeAsyncIterator()
			if stopWhilePaused {
				while let _ = try await iterator.next() {}
			} else {
				for _ in 0..<24 {
					#expect(try await iterator.next() != nil)
				}
				#expect(probe.count == 24)
			}
		}
		#expect(probe.completedCount == 24)
		#expect(probe.failureCount == (stopWhilePaused ? 14 : 0))
		try await channel.close()
		_ = try await channel.finish(acceptAlreadyClosed: true)
		try await providerListener.close()
		_ = try await providerListener.finish(acceptAlreadyClosed: true)
		throw EstablishmentFailure.expected
	}
}
