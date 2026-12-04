// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import NIOSSL
import TailscaleGRPC
import TailscaleTestSupport
import Testing

@Suite("gRPC configured TLS", .timeLimit(.minutes(1)))
struct TLSTests {
	@Test(
		"TLS carries RPCs and enforces trust and hostname verification",
		.disabled(if: GRPCProviderTSan.needsFix, GRPCProviderTSan.reason),
		arguments: ["trusted", "wrong-host", "untrusted", "missing-hostname", "missing-alpn", "wrong-alpn"]
	)

	func tls(mode: String) async throws(any Error) {
		let certificate = try NIOSSLCertificate(bytes: Array(TLSFixtures.certificate.utf8), format: .pem)
		let key = try NIOSSLPrivateKey(bytes: Array(TLSFixtures.privateKey.utf8), format: .pem)
		var serverConfiguration = TLSConfiguration.makeServerConfiguration(
			certificateChain: [.certificate(certificate)],
			privateKey: .privateKey(key)
		)
		serverConfiguration.applicationProtocols = mode == "wrong-alpn" ? ["http/1.1"] : ["h2"]
		let serverTLS = try NIOSSLContext(configuration: serverConfiguration)
		var clientConfiguration = TLSConfiguration.makeClientConfiguration()
		clientConfiguration.applicationProtocols =
			mode == "missing-alpn" ? [] : serverConfiguration.applicationProtocols
		if mode != "untrusted" {
			clientConfiguration.trustRoots = try .certificates([
				NIOSSLCertificate(bytes: Array(TLSFixtures.ca.utf8), format: .pem)
			])
		}
		let clientTLS = try NIOSSLContext(configuration: clientConfiguration)
		try await GRPCFixture.withServer(tls: serverTLS) { node, endpoint, loops, _ in
			try await node.withGRPCClient(
				to: endpoint,
				on: loops,
				tls: clientTLS,
				serverHostname: mode == "missing-hostname"
					? nil : mode == "wrong-host" ? "wrong.invalid" : "localhost"
			) { client in
				var options = CallOptions.defaults
				options.timeout = .seconds(10)
				do {
					let count = try await client.unary(
						request: ClientRequest(message: 1_048_576),
						descriptor: EchoService.echo,
						serializer: CountCodec(),
						deserializer: CountCodec(),
						options: options
					) { try $0.message }
					#expect(mode == "trusted")
					#expect(count == 1_048_576)
				} catch let error as RPCError {
					if mode == "trusted" { throw error }
					#expect(error.code == .unavailable)
				} catch let error as RuntimeError {
					if mode == "trusted" { throw error }
					// A rejected handshake can finish WrappedChannel.connect before
					// unary checks GRPCClient's state. That ordering reports a stopped
					// client; an RPC submitted first instead reports unavailable.
					#expect(error.code == .clientIsStopped)
				}
			}
		}
	}
}
