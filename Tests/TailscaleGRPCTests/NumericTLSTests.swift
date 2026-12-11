// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import NIOSSL
@_spi(TestSupport) import Tailscale
import TailscaleGRPC
import Testing

@Suite("gRPC numeric TLS identity", .timeLimit(.minutes(1)))
struct NumericTLSTests {
	@Test(
		"Numeric string targets verify the IP certificate without sending SNI",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason)
	)
	func numericHostname() async throws(any Error) {
		let certificate = try NIOSSLCertificate(bytes: Array(NumericTLSFixtures.certificate.utf8), format: .pem)
		let key = try NIOSSLPrivateKey(bytes: Array(NumericTLSFixtures.privateKey.utf8), format: .pem)
		var server = TLSConfiguration.makeServerConfiguration(
			certificateChain: [.certificate(certificate)],
			privateKey: .privateKey(key)
		)
		server.applicationProtocols = ["h2"]
		var client = TLSConfiguration.makeClientConfiguration()
		client.applicationProtocols = ["h2"]
		client.trustRoots = .certificates([certificate])
		let clientTLS = try NIOSSLContext(configuration: client)
		try await GRPCFixture.withServer(tls: NIOSSLContext(configuration: server)) { node, endpoint, loops, _ in
			try await node.withGRPCClient(
				to: endpoint.address.description,
				port: endpoint.port,
				on: loops,
				tls: clientTLS
			) { client in
				let count = try await client.unary(
					request: ClientRequest(message: 17),
					descriptor: EchoService.echo,
					serializer: CountCodec(),
					deserializer: CountCodec(),
					options: .defaults
				) { try $0.message }
				#expect(count == 17)
			}
		}
	}
}
