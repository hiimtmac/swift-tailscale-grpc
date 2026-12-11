// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import GRPCNIOTransportHTTP2Posix

extension TailnetServerTransport {
	/// Ordinary gRPC message, compression and HTTP/2 limits. Connection lifetime
	/// belongs to the caller; optional age, idle and flush timers stay disabled.
	public struct Configuration: Sendable {
		public var compression: HTTP2ServerTransport.Config.Compression
		public var http2: HTTP2ServerTransport.Config.HTTP2
		public var rpc: HTTP2ServerTransport.Config.RPC

		public init(
			compression: HTTP2ServerTransport.Config.Compression = .defaults,
			http2: HTTP2ServerTransport.Config.HTTP2 = .defaults,
			rpc: HTTP2ServerTransport.Config.RPC = .defaults
		) {
			self.compression = compression
			self.http2 = http2
			self.rpc = rpc
		}
	}
}
