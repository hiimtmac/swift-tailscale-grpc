// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import TailscaleGRPC
import Testing

@Suite("gRPC streaming and failures", .timeLimit(.minutes(1)))
struct StreamingTests {
	@Test(
		"Client, server and bidirectional streams cross HTTP/2 and bridge window boundaries",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func streaming() async throws(any Error) {
		try await GRPCFixture.withServer { node, endpoint, loops, _ in
			try await node.withGRPCClient(
				to: endpoint,
				on: loops,
				config: .defaults { $0.http2.targetWindowSize = 65_535 }
			) { client in
				let total = try await client.clientStreaming(
					request: StreamingClientRequest { writer in
						for size in [1, 65_536, 1_048_576] { try await writer.write(size) }
					},
					descriptor: EchoService.sum,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { try $0.message }
				#expect(total == 1 + 65_536 + 1_048_576)
				let received = try await client.serverStreaming(
					request: ClientRequest(message: 1_048_576),
					descriptor: EchoService.fanout,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { response in
					var values: [Int] = []
					for try await value in response.messages {
						values.append(value)
						await Task.yield()
					}
					return values
				}
				#expect(received == Array(repeating: 1_048_576, count: 4))
				let echoed = try await client.bidirectionalStreaming(
					request: StreamingClientRequest { writer in
						for size in [1, 65_536, 1_048_576, 2_097_152] { try await writer.write(size) }
					},
					descriptor: EchoService.echo,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { response in
					var values: [Int] = []
					for try await value in response.messages { values.append(value) }
					return values
				}
				#expect(echoed == [1, 65_536, 1_048_576, 2_097_152])
			}
		}
	}

	@Test(
		"RPC deadline cancels a server handler and leaves its connection reusable",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func deadline() async throws(any Error) {
		try await GRPCFixture.withServer { node, endpoint, loops, _ in
			try await node.withGRPCClient(to: endpoint, on: loops) { client in
				var options = CallOptions.defaults
				options.timeout = .milliseconds(25)
				do {
					_ = try await client.unary(
						request: ClientRequest(message: 1),
						descriptor: EchoService.wait,
						serializer: CountCodec(),
						deserializer: CountCodec(),
						options: options
					) { try $0.message }
					Issue.record("Deadline was lost")
				} catch let error as RPCError {
					#expect(error.code == .deadlineExceeded)
				}
				let count = try await client.unary(
					request: ClientRequest(message: 3),
					descriptor: EchoService.echo,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { try $0.message }
				#expect(count == 3)
			}
		}
	}

	@Test(
		"Server errors preserve gRPC status and error trailers",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func status() async throws(any Error) {
		try await GRPCFixture.withServer { node, endpoint, loops, _ in
			try await node.withGRPCClient(to: endpoint, on: loops) { client in
				do {
					_ = try await client.unary(
						request: ClientRequest(message: 1),
						descriptor: EchoService.denied,
						serializer: CountCodec(),
						deserializer: CountCodec(),
						options: .defaults
					) { try $0.message }
					Issue.record("Status was lost")
				} catch let error as RPCError {
					#expect(error.code == .permissionDenied)
					#expect(Array(error.metadata["reason"]) == [.string("test")])
				}
			}
		}
	}
}
