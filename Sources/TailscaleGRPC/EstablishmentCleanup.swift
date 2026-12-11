// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore
import NIOHTTP2

/// The gRPC server keeps mandatory keepalive timer references until
/// channelInactive, including when configuration fails before activation.
/// Supply that terminal event when a partially configured pipeline is removed.
/// Normal connections forward their single inactive event unchanged.
/// See <doc:GRPCTransport#Provider-timers-and-failed-establishment>.
final class EstablishmentCleanup: ChannelInboundHandler, Sendable {
	typealias InboundIn = ByteBuffer
	let inactive: NIOLoopBoundBox<Bool>

	init(on eventLoop: any EventLoop) {
		inactive = .makeBoxSendingValue(false, eventLoop: eventLoop)
	}

	static func install(on channel: any Channel) throws(any Error) {
		// HTTP/2 consumes inactivity before activation. Install after its handler
		// so teardown reaches gRPC's timer owner even for unactivated channels.
		let http2 = try channel.pipeline.syncOperations.handler(type: NIOHTTP2Handler.self)
		try channel.pipeline.syncOperations.addHandler(
			Self(on: channel.eventLoop),
			position: .after(http2)
		)
	}

	func channelInactive(context: ChannelHandlerContext) {
		inactive.value = true
		context.fireChannelInactive()
	}

	func handlerRemoved(context: ChannelHandlerContext) {
		if !inactive.value {
			inactive.value = true
			context.fireChannelInactive()
		}
	}
}
