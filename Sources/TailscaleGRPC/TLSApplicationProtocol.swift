// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import NIOCore
import NIOTLS

/// A verified TLS handshake must also select HTTP/2 before carrying gRPC.
/// Caller-supplied contexts may advertise protocols other than h2.
final class TLSApplicationProtocol: ChannelInboundHandler, Sendable {
	typealias InboundIn = ByteBuffer

	func userInboundEventTriggered(
		context: ChannelHandlerContext,
		event: Any
	) {
		if case .handshakeCompleted(let negotiated) = event as? TLSUserEvent, negotiated != "h2" {
			context.fireErrorCaught(RPCError(code: .unavailable, message: "TLS did not negotiate the h2 protocol"))
			context.close(promise: nil)
			return
		}
		context.fireUserInboundEventTriggered(event)
	}
}
