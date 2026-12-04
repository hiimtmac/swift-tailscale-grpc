// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOSSL
@_spi(AdapterSupport) import Tailscale
@_spi(AdapterSupport) import TailscaleHTTPS
@_spi(AdapterSupport) import TailscaleNIO

/// Owns protocol setup and publication for one accepted TCP scope. The provider
/// drains RPC streams; the bridge joins the transport pumps before returning.
struct ConnectionHandler: Sendable {
	let configuration: HTTP2ServerTransport.ConnectionConfigurator
	let listener: ListenerChannel
	let eventLoopGroup: any EventLoopGroup
	let limits: TCPChannelBridge.Limits
	let transportSecurity: TransportSecurity<NIOSSLContext>

	func handle(stream: borrowing TCPStream) async throws(ChannelBridgeFailure) {
		// Graceful shutdown closes the listener before draining existing RPCs. Idle
		// workers can still accept; close such a connection at once instead of
		// completing TLS/HTTP/2 setup only to fail its publication.
		guard listener.isActive else { return }
		try await TCPChannelBridge(limits: limits, includeAddressHost: true).withChannel(
			stream: stream,
			on: eventLoopGroup.next(),
			setup: { configure(channel: $0) },
			body: { configured, channel in
				try await listener.eventLoop.flatSubmit {
					listener.publish(configured, channel: channel)
				}.get()
				try await channel.closeFuture.get()
			}
		)
	}

	private func configure(
		channel: any Channel
	) -> EventLoopFuture<(ListenerChannel.Connection, any Channel)> {
		channel.eventLoop.makeCompletedFuture {
			let tls: NIOSSLContext?
			switch transportSecurity {
			case .plaintext: tls = nil
			case .managed(let certificate): tls = try certificate.context(http2: true)
			case .custom(let context): tls = context
			}
			guard let options = channel.syncOptions else { throw ChannelError.operationUnsupported }
			// gRPC's socket transports close on EOF; HTTP/2 handles its own stream half-closes.
			try options.setOption(ChannelOptions.allowRemoteHalfClosure, value: false)
			if let tls {
				let drain = TLSShutdownDrain(eventLoop: channel.eventLoop)
				try channel.pipeline.syncOperations.addHandlers(
					drain,
					NIOSSLServerHandler(context: tls),
					TLSShutdownObserver(drain: drain),
					TLSApplicationProtocol(),
					TLSFlushBoundary()
				)
			}
		}.flatMap {
			configuration.configure(
				channel: channel,
				tls: transportSecurity.isPlaintext ? .none : .configured(requireALPN: true)
			)
		}.flatMapThrowing { configured in
			try EstablishmentCleanup.install(on: channel)
			return (configured, channel)
		}
	}
}

extension TransportSecurity {
	fileprivate var isPlaintext: Bool {
		if case .plaintext = self { true } else { false }
	}
}
