// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import GRPCCore
public import GRPCNIOTransportHTTP2Posix
public import Logging
public import NIOCore
public import NIOSSL
import Synchronization
@_spi(AdapterSupport) public import Tailscale
@_spi(AdapterSupport) public import TailscaleHTTPS
@_spi(AdapterSupport) public import TailscaleNIO

/// A gRPC Swift 2 server transport over userspace TCP. Pass this transport to
/// `GRPCServer(transport:services:)` with ordinary generated service handlers.
/// The node and event-loop group must already be running and remain caller-owned.
public final class TailnetServerTransport: ServerTransport, Sendable {
	public typealias Bytes = GRPCNIOTransportBytes
	private typealias Provider = HTTP2ServerTransport.Custom<ListenerFactory>
	private let configuration: Configuration
	private let node: TailscaleNode
	private let endpoint: SocketEndpoint
	private let eventLoopGroup: any EventLoopGroup
	private let maximumConnections: Int
	private let limits: TCPChannelBridge.Limits
	private let transportSecurity: TransportSecurity<NIOSSLContext>
	private let logger: Logger
	private let onListening: @Sendable (SocketEndpoint) async -> Void
	private let state = Mutex(State())

	private struct State {
		var started = false
		var shuttingDown = false
		var context = GRPCServerContext()
		var provider: Provider?
	}

	public init(
		node: TailscaleNode,
		at endpoint: SocketEndpoint,
		on eventLoopGroup: any EventLoopGroup,
		configuration: Configuration = .init(),
		maximumConnections: Int = 64,
		limits: TCPChannelBridge.Limits = .init(),
		transportSecurity: TransportSecurity<NIOSSLContext> = .plaintext,
		logger: Logger = .current,
		onListening: @escaping @Sendable (SocketEndpoint) async -> Void = { _ in }
	) {
		precondition(maximumConnections > 0)
		self.configuration = configuration
		self.node = node
		self.endpoint = endpoint
		self.eventLoopGroup = eventLoopGroup
		self.maximumConnections = maximumConnections
		self.limits = limits
		self.transportSecurity = transportSecurity
		self.logger = logger
		self.onListening = onListening
	}

	public func configure(context: GRPCServerContext) {
		state.withLock { $0.context = context }
	}

	public func beginGracefulShutdown() {
		let provider = state.withLock {
			$0.shuttingDown = true
			return $0.provider
		}
		provider?.beginGracefulShutdown()
	}

	public func listen(
		streamHandler: @escaping @concurrent @Sendable (RPCStream<Inbound, Outbound>, ServerContext) async -> Void
	) async throws(any Error) {
		let canStart = state.withLock {
			guard !$0.started else { return false }
			$0.started = true
			return !$0.shuttingDown
		}
		guard canStart else {
			throw RPCError(code: .failedPrecondition, message: "Server transport has stopped or was already started")
		}
		defer {
			state.withLock {
				$0.provider = nil
				$0.shuttingDown = true
			}
		}
		// As every server adapter does: listen only once the first certificate exists.
		try await transportSecurity.managedCertificate?.ready()
		try await node.withTCPListener(at: endpoint) { listener in
			let endpoint = listener.localEndpoint
			let channel = try ListenerChannel(
				on: eventLoopGroup.next(),
				address: NIOCore::SocketAddress(ipAddress: endpoint.address.description, port: Int(endpoint.port))
			)
			let (configurations, signal) = AsyncStream<HTTP2ServerTransport.ConnectionConfigurator>.makeStream(
				bufferingPolicy: .bufferingNewest(1)
			)
			defer { signal.finish() }
			let factory = ListenerFactory(eventLoopGroup: eventLoopGroup, channel: channel, configuration: signal)
			var config = Provider.Config.defaults
			config.compression = configuration.compression
			config.http2 = configuration.http2
			config.rpc = configuration.rpc
			config.connection.maxIdleTime = nil
			config.connection.maxAge = nil
			config.connection.maxGraceTime = nil
			config.connection.flushCoalescing = nil
			let provider = Provider(listenerFactory: factory, config: config)
			let shutdown = state.withLock {
				provider.configure(context: $0.context)
				$0.provider = provider
				return $0.shuttingDown
			}
			if shutdown { provider.beginGracefulShutdown() }
			do {
				try await withThrowingTaskGroup(of: Void.self) { group in
					defer { group.cancelAll() }
					group.addTask { try await provider.listen(streamHandler: streamHandler) }
					let acceptor = listener.acceptor
					group.addTask { [self] in
						var iterator = configurations.makeAsyncIterator()
						guard let configuration = await iterator.next() else { return }
						await onListening(endpoint)
						try await acceptConnections(acceptor, channel: channel, configuration: configuration)
					}
					// Provider completion means all RPC connections have drained.
					// Cancel remaining blocked accepts, then join the TCP scopes.
					_ = try await group.next()
					group.cancelAll()
				}
			} catch {
				await channel.stop()
				if Task.isCancelled { return }
				throw error
			}
			await channel.stop()
		}
	}

	private func acceptConnections(
		_ acceptor: TCPAcceptor,
		channel: ListenerChannel,
		configuration: HTTP2ServerTransport.ConnectionConfigurator
	) async throws(any Error) {
		let handler = ConnectionHandler(
			configuration: configuration,
			listener: channel,
			eventLoopGroup: eventLoopGroup,
			limits: limits,
			transportSecurity: transportSecurity
		)
		try await withThrowingTaskGroup(of: Void.self) { workers in
			defer { workers.cancelAll() }
			for _ in 0..<maximumConnections {
				workers.addTask { [self] in
					while !Task.isCancelled {
						do throws(SocketScopeError<ChannelBridgeFailure>) {
							try await acceptor.withConnection { stream throws(ChannelBridgeFailure) in
								try await handler.handle(stream: stream)
							}
						} catch {
							switch error {
							case .operation(let failure):
								if Task.isCancelled, failure == .cancelled { return }
								throw error
							case .bodyAndCleanup(_, let cleanup):
								// Report cleanup failures even during cancellation.
								logger.info("gRPC connection cleanup failed", metadata: ["error": "\(cleanup)"])
								if Task.isCancelled { return }
								throw error
							case .body(let failure):
								if Task.isCancelled { return }
								logger.debug("gRPC connection ended", metadata: ["error": "\(failure)"])
							}
						}
					}
				}
			}
			while let _ = try await workers.next() {}
		}
	}
}
