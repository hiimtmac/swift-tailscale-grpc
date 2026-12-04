// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import GRPCCore
@_spi(AdapterSupport) public import Tailscale

extension TailscaleNode {
	/// Identifies the tailnet peer that made an RPC on a tailnet server
	/// transport, from the context's `remotePeer` (`ipv4:<address>:<port>` or
	/// `ipv6:[<address>]:<port>`). Returns nil for any other peer description.
	public func whoIs(_ context: ServerContext) async throws(NodeError) -> PeerIdentity? {
		guard let address = Self.peerAddress(context.remotePeer) else { return nil }
		return try await whoIs(address)
	}

	static func peerAddress(_ peer: String) -> IPAddress? {
		let text: Substring
		// The colon must follow the "ipv4:" prefix; "ipv4:1.2.3.4" without a port
		// formed a reversed range and trapped.
		let addressStart = peer.index(peer.startIndex, offsetBy: 5, limitedBy: peer.endIndex) ?? peer.endIndex
		if peer.hasPrefix("ipv4:"), let colon = peer.lastIndex(of: ":"), colon > addressStart {
			text = peer[addressStart..<colon]
		} else if peer.hasPrefix("ipv6:["), let close = peer.lastIndex(of: "]") {
			text = peer[peer.index(peer.startIndex, offsetBy: 6)..<close]
		} else {
			return nil
		}
		do {
			return try IPAddress(String(text))
		} catch {
			// A malformed peer address identifies no tailnet node.
			return nil
		}
	}
}
