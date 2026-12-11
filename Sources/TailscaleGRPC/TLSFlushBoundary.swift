// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore

/// TLS buffers plaintext until flush, hiding it from channel writability.
/// Flush at HTTP/2 frame-sized intervals so the encoder observes the bridge's
/// backpressure before an entire connection window accumulates inside TLS.
final class TLSFlushBoundary: ChannelOutboundHandler {
	typealias OutboundIn = ByteBuffer
	private var pendingBytes = 0

	func write(
		context: ChannelHandlerContext,
		data: NIOAny,
		promise: EventLoopPromise<Void>?
	) {
		pendingBytes += unwrapOutboundIn(data).readableBytes
		context.write(data, promise: promise)
		// 16 KiB: HTTP/2's default SETTINGS_MAX_FRAME_SIZE (RFC 9113 §6.5.2).
		if pendingBytes >= 16_384 { flush(context: context) }
	}

	func flush(context: ChannelHandlerContext) {
		pendingBytes = 0
		context.flush()
	}
}
