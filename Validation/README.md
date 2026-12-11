# gRPC validation harnesses

| Package | Purpose |
| --- | --- |
| [AdapterValidation](AdapterValidation/README.md) | External consumer tests for core/NIO framework boundaries |
| [ProviderConcurrency](ProviderConcurrency/README.md) | Unsuppressed provider-only reproducer for the open gRPC TSan finding |

These packages remain tracked so a fresh clone can run the checks and recheck the provider TSan finding on provider or compiler updates. [CodeGeneration](CodeGeneration) generates the root test fixture and the [example servers'](../../swift-tailscale-examples/shared/README.md#grpc-counter-sync) counter service. Preserve their exact pins, traits, test definitions and instrumentation. The TSan execution exception and its removal criteria are described in the [provider diagnostic](ProviderConcurrency/README.md).
