// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

@_spi(AdapterSupport) import TailscaleHTTPS
import TailscaleTestSupport
import Testing

@Suite("GRPC managed HTTPS renewal", .timeLimit(.minutes(1)))
struct ManagedCertificateAdapterTests {
	@Test("The adapter serves certificates before and after renewal")
	func renewal() async throws(any Error) {
		try await ManagedCertificateTestSupport.withRenewal { manager, root, renew in
			try await manager.ready()
			let first = try TLSHandshakeProbe.peerCertificate(server: manager.context(http2: false), root: root)
			try await ManagedGRPCAdapterProbe.verify(manager: manager, root: root, expected: first) {
				try await renew()
				return try TLSHandshakeProbe.peerCertificate(server: manager.context(http2: false), root: root)
			}
		}
	}
}
