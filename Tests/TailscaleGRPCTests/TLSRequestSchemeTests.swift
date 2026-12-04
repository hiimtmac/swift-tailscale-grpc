// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore
import NIOEmbedded
import NIOHPACK
import NIOHTTP2
@testable import TailscaleGRPC
import Testing

@Suite("gRPC TLS request scheme")
struct TLSRequestSchemeTests {
	@Test("TLS corrects the initial scheme without adding it to trailers")
	func scheme() async throws(any Error) {
		let loop = NIOAsyncTestingEventLoop()
		let channel = NIOAsyncTestingChannel(loop: loop)
		do {
			try await loop.submit {
				try channel.pipeline.syncOperations.addHandler(TLSRequestScheme())
			}.get()
			let initial = HTTP2Frame.FramePayload.headers(
				.init(headers: [":scheme": "http", ":path": "/test.Echo/Echo", "content-type": "application/grpc"])
			)
			_ = try await channel.writeOutbound(initial)
			let result = try await channel.readOutbound(as: HTTP2Frame.FramePayload.self)
			guard case .headers(let headers) = result else {
				Issue.record("Initial headers were lost")
				throw ChannelError.inappropriateOperationForState
			}
			#expect(headers.headers.first(name: ":scheme") == "https")
			#expect(headers.headers.first(name: ":path") == "/test.Echo/Echo")
			#expect(headers.headers.map(\.name) == [":scheme", ":path", "content-type"])
			_ = try await channel.writeOutbound(
				HTTP2Frame.FramePayload.headers(
					.init(
						headers: ["test": "trailer"],
						endStream: true
					)
				)
			)
			let trailer = try await channel.readOutbound(as: HTTP2Frame.FramePayload.self)
			if case .headers(let headers) = trailer {
				#expect(!headers.headers.contains(name: ":scheme"))
				#expect(headers.endStream)
			} else {
				Issue.record("Trailing headers were lost")
			}
			#expect(try await channel.finish().isClean)
		} catch {
			await loop.shutdownGracefully()
			throw error
		}
		await loop.shutdownGracefully()
	}
}
