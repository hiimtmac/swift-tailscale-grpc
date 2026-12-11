// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

@_spi(TestSupport) import Tailscale
import Testing

@testable import TailscaleGRPC

@Suite("gRPC remote peer addresses for WhoIs")
struct WhoIsPeerTests {
	@Test("IPv4 and bracketed IPv6 peers parse; other descriptions do not")
	func peerAddress() throws {
		#expect(try TailscaleNode.peerAddress("ipv4:100.64.0.2:50051") == IPAddress("100.64.0.2"))
		#expect(try TailscaleNode.peerAddress("ipv6:[fd7a:115c:a1e0::2]:50051") == IPAddress("fd7a:115c:a1e0::2"))
		// Malformed peers without a port are rejected rather than trapping.
		#expect(TailscaleNode.peerAddress("ipv4:100.64.0.2") == nil)
		#expect(TailscaleNode.peerAddress("ipv4:") == nil)
		#expect(TailscaleNode.peerAddress("ipv4") == nil)
		#expect(TailscaleNode.peerAddress("unix:/tmp/socket") == nil)
		#expect(TailscaleNode.peerAddress("in-process:1") == nil)
		#expect(TailscaleNode.peerAddress("ipv4:not-an-address:1") == nil)
		#expect(TailscaleNode.peerAddress("ipv6:[fe80::1%eth0]:1") == nil)
	}
}
