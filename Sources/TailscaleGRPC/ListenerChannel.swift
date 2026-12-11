// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import DequeModule
import GRPCNIOTransportHTTP2Posix
import NIOCore
import Synchronization

/// A control channel for the provider's listener pipeline, with no OS socket.
/// The enclosing task group bounds admission and owns all accepted TCP streams.
/// ChannelCore operations and pipeline events execute only on the event loop.
final class ListenerChannel: Channel, ChannelCore, Sendable {
	typealias Connection = HTTP2ServerTransport.ConnectionConfigurator.ConnectionChannel
	let eventLoop: any EventLoop
	let allocator = ByteBufferAllocator()
	let localAddress: NIOCore::SocketAddress?
	let remoteAddress: NIOCore::SocketAddress? = nil
	let parent: any Channel? = nil
	let closePromise: EventLoopPromise<Void>
	let pipelineStorage = Mutex<ChannelPipeline?>(nil)
	let active = Mutex(false)
	let state: NIOLoopBoundBox<State>

	struct State {
		var closed = false
		var autoRead = true
		var mapper: ConnectionMapper?
		var readPending = false
		var delivering = false
		var publications: Deque<ListenerPublication> = []
	}

	init(
		on loop: any EventLoop,
		address: NIOCore::SocketAddress
	) {
		self.eventLoop = loop
		self.localAddress = address
		self.closePromise = loop.makePromise()
		self.state = .makeBoxSendingValue(State(), eventLoop: loop)
	}

	var pipeline: ChannelPipeline {
		pipelineStorage.withLock {
			if let pipeline = $0 { return pipeline }
			let pipeline = ChannelPipeline(channel: self)
			$0 = pipeline
			return pipeline
		}
	}
	var closeFuture: EventLoopFuture<Void> { closePromise.futureResult }
	var isActive: Bool { active.withLock { $0 } }
	var isWritable: Bool { false }
	var _channelCore: any ChannelCore { self }

	func configure() throws(any Error) -> NIOAsyncChannel<Connection, Never> {
		eventLoop.preconditionInEventLoop()
		let mapper = ConnectionMapper()
		state.value.mapper = mapper
		try pipeline.syncOperations.addHandler(mapper)
		let channel = try NIOAsyncChannel<Connection, Never>(wrappingChannelSynchronously: self)
		active.withLock { $0 = true }
		pipeline.fireChannelRegistered()
		pipeline.fireChannelActive()
		pipeline.read()
		return channel
	}

	func publish(
		_ connection: Connection,
		channel: any Channel
	) -> EventLoopFuture<Void> {
		eventLoop.preconditionInEventLoop()
		guard !state.value.closed else { return eventLoop.makeFailedFuture(ChannelError.ioOnClosedChannel) }
		let completion = eventLoop.makePromise(of: Void.self)
		state.value.publications.append(.init(connection: connection, channel: channel, completion: completion))
		deliverPublications()
		return completion.futureResult
	}

	private func deliverPublications() {
		guard isActive && !state.value.delivering else { return }
		state.value.delivering = true
		defer { state.value.delivering = false }
		while !state.value.closed, state.value.readPending, let publication = state.value.publications.popFirst() {
			state.value.readPending = false
			// Quiescing sees the raw channel before the async listener receives
			// the configured connection. Both deliveries stay on this event loop.
			state.value.mapper?.connection = publication.connection
			pipeline.fireChannelRead(publication.channel)
			state.value.mapper?.connection = nil
			pipeline.fireChannelReadComplete()
			publication.completion.succeed(())
			// Start at the tail so NIOAsyncChannel can withhold further demand.
			// Closed peers must not let workers bypass its queue watermark.
			if state.value.autoRead { pipeline.read() }
		}
	}

	func stop() async {
		eventLoop.execute { self.close0(error: ChannelError.ioOnClosedChannel, mode: .all, promise: nil) }
		do { try await closeFuture.get() } catch {
			preconditionFailure("Listener close failed: \(error)")
		}
	}

	func localAddress0() throws(ChannelError) -> NIOCore::SocketAddress {
		guard let localAddress else { throw .unknownLocalAddress }
		return localAddress
	}

	func remoteAddress0() throws(ChannelError) -> NIOCore::SocketAddress {
		throw .operationUnsupported
	}

	func register0(promise: EventLoopPromise<Void>?) {
		promise?.succeed(())
	}

	func registerAlreadyConfigured0(promise: EventLoopPromise<Void>?) {
		promise?.succeed(())
	}

	func bind0(
		to address: NIOCore::SocketAddress,
		promise: EventLoopPromise<Void>?
	) {
		promise?.fail(ChannelError.operationUnsupported)
	}

	func connect0(
		to address: NIOCore::SocketAddress,
		promise: EventLoopPromise<Void>?
	) {
		promise?.fail(ChannelError.operationUnsupported)
	}

	func write0(
		_ data: NIOAny,
		promise: EventLoopPromise<Void>?
	) {
		promise?.fail(ChannelError.operationUnsupported)
	}

	func flush0() {}
	// Each worker waits for its publication before accepting another connection.
	// The async listener separately bounds entries left behind by closed peers.
	func read0() {
		guard !state.value.closed else { return }
		state.value.readPending = true
		deliverPublications()
	}

	func channelRead0(_ data: NIOAny) {}

	func errorCaught0(error: any Error) {
		close0(error: error, mode: .all, promise: nil)
	}

	func triggerUserOutboundEvent0(
		_ event: Any,
		promise: EventLoopPromise<Void>?
	) {
		promise?.fail(ChannelError.operationUnsupported)
	}

	func close0(
		error: any Error,
		mode: CloseMode,
		promise: EventLoopPromise<Void>?
	) {
		guard !state.value.closed else {
			promise?.fail(ChannelError.alreadyClosed)
			return
		}
		state.value.closed = true
		while let publication = state.value.publications.popFirst() { publication.completion.fail(error) }
		let wasActive = active.withLock {
			let old = $0
			$0 = false
			return old
		}
		if wasActive {
			pipeline.fireChannelInactive()
			pipeline.fireChannelUnregistered()
		}
		eventLoop.execute {
			self.removeHandlers(pipeline: self.pipeline)
			self.state.value.mapper = nil
			self.closePromise.succeed(())
			promise?.succeed(())
		}
	}

	func setOption<Option: ChannelOption>(
		_ option: Option,
		value: Option.Value
	) -> EventLoopFuture<Void> {
		eventLoop.submit {
			guard !self.state.value.closed else { throw ChannelError.ioOnClosedChannel }
			guard option is ChannelOptions.Types.AutoReadOption else { throw ChannelError.operationUnsupported }
			self.state.value.autoRead = value as! Bool
			if self.state.value.autoRead { self.pipeline.read() }
		}
	}

	func getOption<Option: ChannelOption>(_ option: Option) -> EventLoopFuture<Option.Value> {
		eventLoop.submit {
			guard option is ChannelOptions.Types.AutoReadOption else { throw ChannelError.operationUnsupported }
			return self.state.value.autoRead as! Option.Value
		}
	}
}
