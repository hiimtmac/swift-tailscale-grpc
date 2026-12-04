// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
import Testing

@Suite("gRPC embedded hostname routing", .timeLimit(.minutes(1)))
struct HostnameTests {
	@Test(
		"MagicDNS preserves the original authority and explicit overrides",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason),
		arguments: [false, true]
	)
	func hostname(overrideAuthority: Bool) async throws(any Error) {
		try await GRPCFixture.withServer(hostname: "echo.tail.test.") { node, endpoint, loops, _ in
			let hostname = "EcHo.tail.test."
			var config = HTTP2ClientTransport.WrappedChannel.Config.defaults
			if overrideAuthority { config.http2.authority = "service.example" }
			let expected = config.http2.authority ?? hostname
			try await node.withGRPCClient(to: hostname, port: endpoint.port, on: loops, config: config) { client in
				let value = try await client.unary(
					request: ClientRequest(message: 13, metadata: ["expected-authority": .string(expected)]),
					descriptor: EchoService.echo,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { try $0.message }
				#expect(value == 13)
			}
		}
	}
}
