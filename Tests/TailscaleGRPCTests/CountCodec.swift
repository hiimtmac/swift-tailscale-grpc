// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import Testing

// Project-authored codec: message size is the value, and every byte must be 7.
// No pointer conversion is needed to exercise the provider's framing and flow control.
struct CountCodec: MessageSerializer, MessageDeserializer {
	func serialize<Bytes: GRPCContiguousBytes>(_ message: Int) -> Bytes {
		Bytes(repeating: 7, count: message)
	}

	func deserialize<Bytes: GRPCContiguousBytes>(_ bytes: Bytes) throws(RPCError) -> Int {
		guard let value = bytes as? GRPCNIOTransportBytes,
			value == GRPCNIOTransportBytes(repeating: 7, count: bytes.count)
		else { throw RPCError(code: .dataLoss, message: "Corrupt payload") }
		return bytes.count
	}
}
