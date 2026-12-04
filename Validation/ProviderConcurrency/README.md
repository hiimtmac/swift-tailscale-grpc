# gRPC provider concurrency diagnostic

This focused reproducer uses unmodified gRPC Swift 2.4.4 and its in-process transport. It imports no swift-tailscale or NIO code. Five hundred client scopes make four concurrent calls each to an absent service; all 2,000 must report `unimplemented` before joined shutdown.

Run one build or test at a time:

```sh
swift run --package-path Validation/ProviderConcurrency --scratch-path .build/grpc-concurrency-debug GRPCConcurrencyProbe
swift run --package-path Validation/ProviderConcurrency --scratch-path .build/grpc-concurrency-tsan --sanitize thread GRPCConcurrencyProbe
```

On Linux arm64 / Swift 6.4.1, debug exits zero. TSan completes the value checks, reports 15 access races in mutex-protected client/server state, and exits 66. The adapter first reported the same client-state access pattern. The retained standard-library `../swift-tailscale/scripts/runtime/MutexContentionProbe.swift` independently reports one access race and exits 66 on the same host. These results support a toolchain/provider investigation; they do not establish a general false-positive exception or authorize suppressions. The adapter's own tests carry a narrowly scoped execution exception: under TSan on Linux arm64 with Swift 6.4.1 only, the twelve test definitions that execute scoped `GRPCClient` RPCs are skipped (`Tests/TailscaleGRPCTests/GRPCProviderTSan.swift`). They stay compiled and instrumented, and debug, release and ASan run them. This standalone diagnostic remains unsuppressed for provider and toolchain rechecks.

Recheck this diagnostic and all gRPC tests on provider or toolchain updates; the exception is removed once both are clean with instrumentation verified. The commands above generate fresh debug and unsuppressed TSan output; the historical traces are not distributed.
