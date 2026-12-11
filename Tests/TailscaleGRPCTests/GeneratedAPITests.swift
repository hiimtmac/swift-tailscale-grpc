// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import TailscaleGRPC
import Testing

@Suite("Generated gRPC client and server APIs", .timeLimit(.minutes(1)))
struct GeneratedAPITests {
	@Test(
		"Provider-generated unary and streaming calls need only a transport change",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func generated() async throws(any Error) {
		try await GRPCFixture.withServer(services: [GeneratedService()]) { node, endpoint, loops, _ in
			try await node.withGRPCClient(to: endpoint, on: loops) { grpc in
				let client = Example_Echo.Client(wrapping: grpc)
				#expect(try await client.unary(131_072) == 131_072)
				let uploaded = try await client.upload { writer in
					try await writer.write(65_536)
					try await writer.write(17)
				}
				#expect(uploaded == 65_553)
				let downloaded = try await client.download(131_072) { response in
					var values: [Int] = []
					for try await value in response.messages { values.append(value) }
					return values
				}
				#expect(downloaded == [131_072, 131_072, 131_072])
				let chatted = try await client.chat { writer in
					try await writer.write(1)
					try await writer.write(262_144)
				} onResponse: { response in
					var values: [Int] = []
					for try await value in response.messages { values.append(value) }
					return values
				}
				#expect(chatted == [1, 262_144])
			}
		}
	}
}
