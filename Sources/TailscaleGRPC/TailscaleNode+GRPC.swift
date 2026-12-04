// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import GRPCCore
public import GRPCNIOTransportHTTP2Posix
public import NIOCore
public import NIOSSL
@_spi(AdapterSupport) public import Tailscale
@_spi(AdapterSupport) public import TailscaleNIO

extension TailscaleNode {
	/// Runs an ordinary gRPC client on one userspace TCP connection. Generated
	/// clients, interceptors and call options remain unchanged. The node and
	/// event loops remain caller-owned. Re-enter the scope to reconnect.
	/// Optional connection timers are disabled; RPC deadlines remain available.
	public func withGRPCClient<Value: Sendable>(
		to endpoint: SocketEndpoint,
		on eventLoopGroup: any EventLoopGroup,
		config: HTTP2ClientTransport.WrappedChannel.Config = .defaults,
		serviceConfig: ServiceConfig = ServiceConfig(),
		interceptors: [any ClientInterceptor] = [],
		tls: NIOSSLContext? = nil,
		serverHostname: String? = nil,
		limits: TCPChannelBridge.Limits = .init(),
		body: @Sendable (GRPCClient<HTTP2ClientTransport.WrappedChannel>) async throws(any Error) -> Value
	) async throws(SocketScopeError<ChannelBridgeFailure>) -> Value {
		var configuration = config
		if configuration.http2.authority == nil {
			configuration.http2.authority = serverHostname ?? endpoint.description
		}
		configuration.connection.maxIdleTime = nil
		configuration.connection.keepalive = nil
		configuration.connection.flushCoalescing = nil
		if tls != nil {
			let callback = configuration.channelDebuggingCallbacks.onCreateHTTP2Stream
			configuration.channelDebuggingCallbacks.onCreateHTTP2Stream = { channel in
				channel.eventLoop.makeCompletedFuture {
					try channel.pipeline.syncOperations.addHandler(TLSRequestScheme(), position: .first)
				}.flatMap { callback?(channel) ?? channel.eventLoop.makeSucceededVoidFuture() }
			}
		}
		let configurationCopy = configuration
		let eventLoop = eventLoopGroup.next()
		return try await withTCPConnection(to: endpoint) { stream throws(ChannelBridgeFailure) in
			try await TCPChannelBridge(limits: limits, includeAddressHost: true).withChannel(
				stream: stream,
				on: eventLoop,
				configure: { channel in
					// Match gRPC's socket transports: EOF ends the HTTP/2 connection.
					try await channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: false).get()
					if let tls {
						try await eventLoop.submit {
							let drain = TLSShutdownDrain(eventLoop: eventLoop)
							try channel.pipeline.syncOperations.addHandlers(
								drain,
								NIOSSLClientHandler(context: tls, serverHostname: serverHostname),
								TLSShutdownObserver(drain: drain),
								TLSApplicationProtocol(),
								TLSFlushBoundary()
							)
						}.get()
					}
					return try await HTTP2ClientTransport.WrappedChannel.wrapping(
						config: configurationCopy,
						serviceConfig: serviceConfig
					) { configure in
						try await configure(channel).get()
					}
				},
				body: { transport in
					try await GRPCCore::withGRPCClient(
						transport: transport,
						interceptors: interceptors,
						handleClient: body
					)
				}
			)
		}
	}
}

extension TailscaleNode {
	/// Resolves through embedded MagicDNS and preserves the original authority
	/// and TLS hostname. No host DNS resolver or OS TCP socket is used.
	public func withGRPCClient<Value: Sendable>(
		to hostname: String,
		port: UInt16,
		on eventLoopGroup: any EventLoopGroup,
		family: IPAddressFamily = .any,
		config: HTTP2ClientTransport.WrappedChannel.Config = .defaults,
		serviceConfig: ServiceConfig = ServiceConfig(),
		interceptors: [any ClientInterceptor] = [],
		tls: NIOSSLContext? = nil,
		limits: TCPChannelBridge.Limits = .init(),
		body: @Sendable (GRPCClient<HTTP2ClientTransport.WrappedChannel>) async throws(any Error) -> Value
	) async throws(SocketScopeError<ChannelBridgeFailure>) -> Value {
		let answer: ResolvedHost
		do { answer = try await resolve(hostname, family: family) } catch {
			throw .operation(error)
		}
		var configuration = config
		if configuration.http2.authority == nil { configuration.http2.authority = hostname }
		// SNI carries DNS names only. A numeric target instead uses NIOSSL's
		// peer-address certificate verification; authority keeps the input name.
		let tlsHostname: String?
		do {
			_ = try IPAddress(hostname)
			tlsHostname = nil
		} catch {
			// Not a numeric address, so the target is a DNS name suitable for SNI.
			tlsHostname = hostname
		}
		return try await withGRPCClient(
			to: answer.endpoint(port: port),
			on: eventLoopGroup,
			config: configuration,
			serviceConfig: serviceConfig,
			interceptors: interceptors,
			tls: tls,
			serverHostname: tlsHostname,
			limits: limits,
			body: body
		)
	}
}
