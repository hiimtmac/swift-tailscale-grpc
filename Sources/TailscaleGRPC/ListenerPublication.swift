// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore

/// A worker retains its TCP scope until the listener accepts this publication.
/// The fixed worker count bounds these pending entries. Closing the listener fails them all.
struct ListenerPublication: Sendable {
	let connection: ListenerChannel.Connection
	let channel: any Channel
	let completion: EventLoopPromise<Void>
}
