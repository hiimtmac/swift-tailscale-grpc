# gRPC adapter consumer checks

This development-only SwiftPM package compiles the public gRPC adapter from a separate consumer package. Its boundary tests link to the canonical project tests and fixtures in `Tests/TailscaleGRPCTests` and `Tests/TailscaleNIOTests`; they do not duplicate those sources. The runnable gRPC application is the [example servers' counter sync](../../../swift-tailscale-examples/shared/README.md#grpc-counter-sync), and the adapter design and acceptance live in [the gRPC documentation](../../Sources/TailscaleGRPC/TailscaleGRPC.docc/GRPCGettingStarted.md).

Run from this package's root, one build or test at a time:

```sh
swift test --package-path Validation/AdapterValidation \
  --scratch-path .build/grpc-boundary/debug --no-parallel \
  --disable-automatic-resolution
python3 ../swift-tailscale/scripts/test-tsan.py --package-path Validation/AdapterValidation
```

The independent [provider concurrency diagnostic](../ProviderConcurrency) imports no swift-tailscale code and retains the unsuppressed upstream TSan reproducer. The consumer package keeps its own exact `Package.resolved`; it does not run provider-owned test suites.
