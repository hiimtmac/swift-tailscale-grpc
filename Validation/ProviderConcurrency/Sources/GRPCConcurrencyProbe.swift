// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCInProcessTransport

/// Focused provider diagnostic: no swift-tailscale, NIO, TCP, TLS or generated stubs.
@main
enum Probe {
	static func main() async throws(any Error) {
		for _ in 0..<500 {
			let transport = InProcessTransport()
			let server = GRPCServer(transport: transport.server, services: [])
			try await withThrowingTaskGroup(of: Void.self) { group in
				group.addTask { try await server.serve() }
				defer { server.beginGracefulShutdown(); group.cancelAll() }
				try await withGRPCClient(transport: transport.client) { client in
					try await withThrowingTaskGroup(of: Void.self) { calls in
						for _ in 0..<4 {
							calls.addTask {
								do {
									_ = try await client.unary(
										request: ClientRequest(message: [UInt8]()),
										descriptor: .init(
											service: .init(fullyQualifiedService: "probe.Service"),
											method: "Missing"
										),
										serializer: BytesCodec(),
										deserializer: BytesCodec(),
										options: .defaults
									) { try $0.message }
									preconditionFailure("Missing service unexpectedly succeeded")
								} catch let error as RPCError {
									precondition(error.code == .unimplemented)
								}
							}
						}
						try await calls.waitForAll()
					}
				}
			}
		}
		print("2,000 expected unimplemented RPCs completed")
	}
}

struct BytesCodec: MessageSerializer, MessageDeserializer {
	func serialize<Bytes: GRPCContiguousBytes>(_ message: [UInt8]) -> Bytes { Bytes(message) }
	func deserialize<Bytes: GRPCContiguousBytes>(_ serializedMessageBytes: Bytes) throws(RPCError) -> [UInt8] {
		guard let bytes = serializedMessageBytes as? [UInt8] else {
			throw RPCError(code: .internalError, message: "Expected in-process bytes")
		}
		return bytes
	}
}
