// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore

/// Ordinary generated service conformance; it has no Tailscale transport code.
struct GeneratedService: Example_Echo.SimpleServiceProtocol {
	func unary(
		request: Int,
		context: ServerContext
	) async throws(any Error) -> Int {
		request
	}

	func upload(
		request: RPCAsyncSequence<Int, any Error>,
		context: ServerContext
	) async throws(any Error) -> Int {
		var total = 0
		for try await message in request { total += message }
		return total
	}

	func download(
		request: Int,
		response: RPCWriter<Int>,
		context: ServerContext
	) async throws(any Error) {
		for _ in 0..<3 { try await response.write(request) }
	}

	func chat(
		request: RPCAsyncSequence<Int, any Error>,
		response: RPCWriter<Int>,
		context: ServerContext
	) async throws(any Error) {
		for try await message in request { try await response.write(message) }
	}
}
