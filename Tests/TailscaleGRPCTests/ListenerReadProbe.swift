// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore
import Synchronization

final class ListenerReadProbe: ChannelInboundHandler, Sendable {
	typealias InboundIn = any Channel
	private let reads = Mutex(0)
	private let completions = Mutex((total: 0, failures: 0))
	var count: Int { reads.withLock { $0 } }
	var completedCount: Int { completions.withLock { $0.total } }
	var failureCount: Int { completions.withLock { $0.failures } }

	func completed(_ result: Result<Void, any Error>) {
		completions.withLock {
			$0.total += 1
			if case .failure = result { $0.failures += 1 }
		}
	}

	func channelRead(
		context: ChannelHandlerContext,
		data: NIOAny
	) {
		reads.withLock { $0 += 1 }
		context.fireChannelRead(data)
	}
}
