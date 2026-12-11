// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
@testable import TailscaleGRPC
import Testing

enum EstablishmentFailure: Error { case expected }

struct FailedEstablishmentFactory: HTTP2ServerTransport.ListenerFactory {
	let loop: NIOAsyncTestingEventLoop
	var eventLoopGroup: any EventLoopGroup { loop }

	func makeListeningChannel(
		listenerConfigurator: HTTP2ServerTransport.ListenerConfigurator,
		connectionConfigurator: HTTP2ServerTransport.ConnectionConfigurator
	) async throws(any Error) -> NIOAsyncChannel<
		HTTP2ServerTransport.ConnectionConfigurator.ConnectionChannel, Never
	> {
		let listener = NIOAsyncTestingChannel(loop: loop)
		try await loop.flatSubmit { listenerConfigurator.configure(channel: listener) }.get()
		let channel = NIOAsyncTestingChannel(loop: loop)
		_ = try await loop.flatSubmit { connectionConfigurator.configure(channel: channel, tls: .none) }.get()
		try await loop.submit { try EstablishmentCleanup.install(on: channel) }.get()
		#expect(!channel.isActive)
		try await channel.close()
		_ = try await channel.finish(acceptAlreadyClosed: true)
		try await listener.close()
		_ = try await listener.finish(acceptAlreadyClosed: true)
		throw EstablishmentFailure.expected
	}
}
