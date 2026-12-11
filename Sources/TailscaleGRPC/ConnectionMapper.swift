// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore

final class ConnectionMapper: ChannelInboundHandler {
	typealias InboundIn = any Channel
	typealias InboundOut = ListenerChannel.Connection
	var connection: InboundOut?

	func channelRead(
		context: ChannelHandlerContext,
		data: NIOAny
	) {
		if let connection { context.fireChannelRead(wrapInboundOut(connection)) }
	}
}
