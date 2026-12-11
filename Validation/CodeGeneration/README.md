# gRPC source generator

This pinned development tool generates the adapter gRPC test fixture and the [example servers'](../../../swift-tailscale-examples/shared) counter service using grpc-swift 2.4.4's `GRPCCodeGen` API. The fixture uses the tests' own codec; the demo uses the provider's well-known protobuf types. Neither requires a host `protoc` executable. The generated files keep the provider's API and make `throws(any Error)` explicit for the project language style.

Run from this package's root:

```sh
swift run --package-path Validation/CodeGeneration Generate --testing > Tests/TailscaleGRPCTests/Echo.grpc.swift
swift run --package-path Validation/CodeGeneration Generate --demo-counter > ../swift-tailscale-examples/shared/Sources/TailnetDemoSupport/Counter.grpc.swift
swift format format --in-place Tests/TailscaleGRPCTests/Echo.grpc.swift ../swift-tailscale-examples/shared/Sources/TailnetDemoSupport/Counter.grpc.swift
```

The exact generator and transitive versions are in this package's `Package.resolved`. Generated source is checked in so ordinary builds do not run a generator plugin.
