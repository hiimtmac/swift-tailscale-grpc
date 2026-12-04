// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Testing

// The retained reports identify upstream GRPCClient/WrappedChannel state.
// RPC clients run connection work concurrently with calls/shutdown. Reports
// recur in different tests of that shared provider path; channel/server-only
// probes remain active. Keep these tests compiled and instrumented; only execution is skipped on
// the reproduced host/toolchain. Newer compilers run them automatically.
// Scope: every test that runs scoped GRPCClient RPCs. Remove the exception once
// a toolchain runs them cleanly under TSan.
enum GRPCProviderTSan {
	static var needsFix: Bool {
		#if SWIFT_TAILSCALE_TSAN && os(Linux) && arch(arm64) && compiler(>=6.4.1) && compiler(<6.4.4)
			true
		#else
			false
		#endif
	}

	static let reason: Comment =
		"gRPC provider state TSan reports on Linux arm64 Swift 6.4.1-6.4.3; execution is skipped, not the build"
}
