// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore
import NIOHPACK
import NIOHTTP2

/// WrappedChannel (through the pinned 2.13.1) hardcodes http even when its supplied channel uses TLS.
/// Correct the pseudo-header before the provider's HTTP/2 encoder processes it.
/// All other headers and framing remain provider-owned.
final class TLSRequestScheme: ChannelOutboundHandler {
	typealias OutboundIn = HTTP2Frame.FramePayload
	typealias OutboundOut = HTTP2Frame.FramePayload

	func write(
		context: ChannelHandlerContext,
		data: NIOAny,
		promise: EventLoopPromise<Void>?
	) {
		var frame = unwrapOutboundIn(data)
		if case .headers(var headers) = frame, headers.headers.contains(name: ":scheme") {
			// replaceOrAdd appends, which would put a pseudo-header after regular
			// metadata. Preserve both original order and HPACK indexing policy.
			var corrected = HPACKHeaders()
			corrected.reserveCapacity(headers.headers.count)
			for header in headers.headers {
				corrected.add(
					name: header.name,
					value: header.name == ":scheme" ? "https" : header.value,
					indexing: header.indexable
				)
			}
			headers.headers = corrected
			frame = .headers(headers)
		}
		context.write(wrapOutboundOut(frame), promise: promise)
	}
}
