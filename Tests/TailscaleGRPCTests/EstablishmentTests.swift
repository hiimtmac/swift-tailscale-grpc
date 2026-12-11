// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
@testable import TailscaleGRPC
import Testing

@Suite("gRPC establishment cleanup", .timeLimit(.minutes(1)))
struct EstablishmentTests {
	@Test("A configured server connection can fail before activation without retaining its timers")
	func beforeActivation() async throws(any Error) {
		let loop = NIOAsyncTestingEventLoop()
		do {
			let provider = HTTP2ServerTransport.Custom(
				listenerFactory: FailedEstablishmentFactory(loop: loop),
				config: .defaults
			)
			do {
				try await provider.listen { _, _ in Issue.record("No RPC is expected") }
				Issue.record("Establishment failure was lost")
			} catch let error as EstablishmentFailure {
				#expect(error == .expected)
			}
		} catch {
			await loop.run()
			await loop.shutdownGracefully()
			throw error
		}
		// Provider readiness completion is enqueued from the task. Drain it
		// before shutdown marks the testing loop as closing.
		await loop.run()
		await loop.shutdownGracefully()
	}
}
