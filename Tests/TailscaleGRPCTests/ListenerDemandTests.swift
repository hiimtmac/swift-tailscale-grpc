// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOEmbedded
import Synchronization
@testable import TailscaleGRPC
import Testing

@Suite("gRPC listener backpressure", .timeLimit(.minutes(1)))
struct ListenerDemandTests {
	@Test("A stalled consumer bounds queued connections and resumes on demand", arguments: [false, true])
	func demand(stopWhilePaused: Bool) async throws(any Error) {
		let loop = NIOAsyncTestingEventLoop()
		do {
			let provider = HTTP2ServerTransport.Custom(
				listenerFactory: ListenerDemandFactory(loop: loop, stopWhilePaused: stopWhilePaused),
				config: .defaults
			)
			do {
				try await provider.listen { _, _ in Issue.record("No RPC is expected") }
				Issue.record("Probe termination was lost")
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
