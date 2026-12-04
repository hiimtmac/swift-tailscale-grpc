// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import Testing

struct EchoService: RegistrableRPCService {
	static let echo = MethodDescriptor(fullyQualifiedService: "tests.Echo", method: "Echo")
	static let sum = MethodDescriptor(fullyQualifiedService: "tests.Echo", method: "Sum")
	static let fanout = MethodDescriptor(fullyQualifiedService: "tests.Echo", method: "Fanout")
	static let wait = MethodDescriptor(fullyQualifiedService: "tests.Echo", method: "Wait")
	static let denied = MethodDescriptor(fullyQualifiedService: "tests.Echo", method: "Denied")

	func registerMethods<Transport: ServerTransport>(with router: inout RPCRouter<Transport>) {
		router.registerHandler(forMethod: Self.sum, deserializer: CountCodec(), serializer: CountCodec()) {
			request,
			_ in
			var total = 0
			for try await message in request.messages { total += message }
			let result = total
			return StreamingServerResponse { writer in
				try await writer.write(result)
				return [:]
			}
		}
		router.registerHandler(forMethod: Self.fanout, deserializer: CountCodec(), serializer: CountCodec()) {
			request,
			_ in
			let request = try await ServerRequest(stream: request)
			return StreamingServerResponse { writer in
				for _ in 0..<4 { try await writer.write(request.message) }
				return [:]
			}
		}
		router.registerHandler(forMethod: Self.wait, deserializer: CountCodec(), serializer: CountCodec()) {
			_,
			context in
			StreamingServerResponse { _ in
				try await context.cancellation.cancelled
				return [:]
			}
		}
		router.registerHandler(forMethod: Self.denied, deserializer: CountCodec(), serializer: CountCodec()) {
			_,
			_ in
			throw RPCError(code: .permissionDenied, message: "Denied", metadata: ["reason": "test"])
		}
		router.registerHandler(forMethod: Self.echo, deserializer: CountCodec(), serializer: CountCodec()) {
			request,
			context in
			#expect(context.remotePeer.contains("100.64.0.1") || context.remotePeer.contains("fd7a::1"))
			let expectedAuthority = Array(request.metadata["expected-authority"])
			if !expectedAuthority.isEmpty {
				#expect(Array(request.metadata[":authority"]) == expectedAuthority)
			}
			return StreamingServerResponse(metadata: ["test": "response"]) { writer in
				for try await message in request.messages { try await writer.write(message) }
				return ["test": "trailer"]
			}
		}
	}
}
