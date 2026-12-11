// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCNIOTransportHTTP2Posix
import NIOCore

struct ListenerFactory: HTTP2ServerTransport.ListenerFactory {
	let eventLoopGroup: any EventLoopGroup
	let channel: ListenerChannel
	let configuration: AsyncStream<HTTP2ServerTransport.ConnectionConfigurator>.Continuation

	func makeListeningChannel(
		listenerConfigurator: HTTP2ServerTransport.ListenerConfigurator,
		connectionConfigurator: HTTP2ServerTransport.ConnectionConfigurator
	) async throws(any Error) -> NIOAsyncChannel<ListenerChannel.Connection, Never> {
		let listener = try await channel.eventLoop.flatSubmit {
			listenerConfigurator.configure(channel: channel).flatMapThrowing { try channel.configure() }
		}.get()
		configuration.yield(connectionConfigurator)
		configuration.finish()
		return listener
	}
}
