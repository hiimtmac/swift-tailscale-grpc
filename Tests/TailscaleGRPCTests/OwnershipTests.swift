// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import PlatformFoundation
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
@_spi(AdapterSupport) import TailscaleNIO
import Testing

@Suite("gRPC scoped ownership", .timeLimit(.minutes(1)))
struct OwnershipTests {
	@Test(
		"Independent gRPC clients share a running node and event-loop group",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func sharedNode() async throws(any Error) {
		if ProcessInfo.processInfo.environment["SWIFT_TAILSCALE_BRIDGE_DIR"] != nil {
			try await GRPCFixture.liveComposition()
			return
		}
		try await GRPCFixture.withServer(services: [GeneratedService()], composed: true) {
			node,
			endpoint,
			loops,
			_ in
			try await withThrowingTaskGroup(of: Int.self) { clients in
				for value in 1...4 {
					clients.addTask {
						try await node.withGRPCClient(to: endpoint, on: loops) { grpc in
							try await Example_Echo.Client(wrapping: grpc).unary(value * 65_536)
						}
					}
				}
				var results: [Int] = []
				for try await result in clients { results.append(result) }
				#expect(results.sorted() == [65_536, 131_072, 196_608, 262_144])
			}
		}
	}

	@Test(
		"Client scope failure preserves the application error and leaves the node reusable",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func applicationFailure() async throws(any Error) {
		try await GRPCFixture.withServer(services: [GeneratedService()], composed: true) {
			node,
			endpoint,
			loops,
			_ in
			do throws(SocketScopeError<ChannelBridgeFailure>) {
				try await node.withGRPCClient(to: endpoint, on: loops) { _ in
					throw ApplicationFailure.expected
				}
				Issue.record("Application failure was lost")
			} catch {
				if case .body(.application(let cause)) = error {
					#expect(cause as? ApplicationFailure == .expected)
				} else {
					Issue.record(error)
				}
			}
			try await node.withGRPCClient(to: endpoint, on: loops) { grpc in
				let value = try await Example_Echo.Client(wrapping: grpc).unary(42)
				#expect(value == 42)
			}
		}
	}

	@Test("Cancelling a listening server joins its blocked accepts and releases the port")
	func cancelListening() async throws(any Error) {
		try await GRPCFixture.withServer(cancelServer: true) { _, _, _, _ in }
	}
}

private enum ApplicationFailure: Error { case expected }
