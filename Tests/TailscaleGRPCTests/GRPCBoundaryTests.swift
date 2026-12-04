// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
@_spi(TestSupport) import Tailscale
@_spi(AdapterSupport) import TailscaleNIO
@_spi(TestSupport) import TailscaleTestSupport
import Testing

@Suite("gRPC public connection boundary", .timeLimit(.minutes(1)))
struct GRPCBoundaryTests {
	@Test("Wrapped gRPC channel sends its preface over TCP and joins peer EOF before SETTINGS")
	func realTCP() async throws(any Error) {
		try await BridgeConnectionFixture.withPair { stream, loop in
			try await TCPChannelBridge().withChannel(
				stream: stream,
				on: loop,
				configure: { channel in
					try await HTTP2ClientTransport.WrappedChannel.wrapping { configure in
						try await loop.flatSubmit { configure(channel) }.get()
					}
				},
				body: { transport in try await transport.connect() }
			)
		} client: { stream throws(NodeError) in
			var preface: [UInt8] = []
			while preface.count < 24 {
				guard let bytes = try await stream.receive(maximumLength: 24 - preface.count) else {
					throw .connectionReset
				}
				preface.append(contentsOf: bytes)
			}
			#expect(preface == Array("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8))
			try await stream.finishSending()
		}
	}

	@Test("Timer-free gRPC configuration cleans up after failure before activation")
	func failedConfiguration() async throws(any Error) {
		// Supported configuration for a caller-owned lifetime. The independent
		// default-idle-timer leak remains in the retained provider reproducer.
		let config = HTTP2ClientTransport.WrappedChannel.Config.defaults {
			$0.connection.maxIdleTime = nil
			$0.connection.keepalive = nil
			$0.connection.flushCoalescing = nil
		}
		try await BridgeConnectionFixture.withPair { stream, loop in
			do throws(ChannelBridgeFailure) {
				try await TCPChannelBridge().withChannel(
					stream: stream,
					on: loop,
					configure: { channel in
						_ = try await HTTP2ClientTransport.WrappedChannel.wrapping(config: config) { configure in
							try await loop.flatSubmit { configure(channel) }.get()
						}
						#expect(!channel.isActive)
						throw IntegrationProbeError.external("configured then failed")
					},
					body: { _ in Issue.record("Failed setup must not run application work") }
				)
				Issue.record("Configuration failure was lost")
			} catch {
				if case .configuration(let cause) = error {
					#expect(cause as? IntegrationProbeError == .external("configured then failed"))
				} else {
					Issue.record(error)
				}
			}
		} client: { stream throws(NodeError) in
			#expect(try await stream.receive() == nil)
		}
	}

	@Test("A separate package can configure the supported wrapped-channel client and join its closure")
	func clientFactory() async throws(IntegrationProbeError) {
		let loop = NIOAsyncTestingEventLoop()
		do {
			let channel = NIOAsyncTestingChannel(loop: loop)
			let transport = try await HTTP2ClientTransport.WrappedChannel.wrapping { configure in
				let configured = try await configure(channel).get()
				try await channel.connect(to: SocketAddress(ipAddress: "100.64.0.42", port: 443))
				return configured
			}
			// No socket or RPC is opened. This checks the public integration hook,
			// including completion after activation but before peer SETTINGS.
			#expect(channel.isActive)
			try await channel.close()
			try await transport.connect()
			var preface: [UInt8] = []
			while let part = try await channel.readOutbound(as: IOData.self) {
				guard case .byteBuffer(let buffer) = part else {
					throw IntegrationProbeError.external("unexpected file-region preface")
				}
				preface.append(contentsOf: buffer.readableBytesView)
			}
			#expect(preface.starts(with: "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8))
			// NIOAsyncChannel forwards a diagnostic copy of the close event to
			// the testing-channel tail. Its gRPC type is package-private, so only
			// check the event count; transport.connect() consumes the actual event.
			var closeEvents = 0
			while let _ = try await channel.readInbound(as: (any Sendable).self) {
				closeEvents += 1
			}
			#expect(closeEvents == 1)
			let leftovers = try await channel.finish(acceptAlreadyClosed: true)
			#expect(leftovers.isClean)
		} catch {
			await loop.shutdownGracefully()
			throw .external(String(describing: error))
		}
		// The channel and the testing event loop have separate lifetimes. Drain
		// the loop's scheduled work as well as closing the channel pipeline.
		await loop.shutdownGracefully()
	}
}
