# Getting started with gRPC over Tailscale

Serve generated gRPC services on a tailnet address and call them from another node, keeping gRPC's own APIs.

## Overview

gRPC Swift 2 separates RPC machinery (`GRPCCore`) from transports. This product supplies a server transport and a client scope that carry gRPC's HTTP/2 transport over the node's userspace TCP stack instead of operating-system sockets. Generated clients and services, interceptors, call options, serializers, deadlines and cancellation are unchanged and remain owned by the gRPC provider.

The reviewed providers are `grpc-swift-2` 2.4.4 and `grpc-swift-nio-transport` 2.13.1, both unchanged external dependencies.

## Add the dependency

Select the `TailscaleGRPC` product from `swift-tailscale-grpc`. Core consumers never resolve or link gRPC. Serialization is your choice: the example servers add `grpc-swift-protobuf` and SwiftProtobuf themselves; neither is a dependency of this product. gRPC's Posix transport links Service Lifecycle through `NIOCertificateReloading`; that does not select `TailscaleServiceLifecycle`.

## Serve

Pass a ``TailnetServerTransport`` to `GRPCServer(transport:services:)`:

```swift
let server = GRPCServer(
    transport: TailnetServerTransport(node: node, at: endpoint, on: loops),
    services: [EchoService()]
)
try await server.serve()
```

``TailnetServerTransport/Configuration`` exposes the provider's compression, HTTP/2 and RPC settings. Generated services see the actual userspace local and remote addresses through the standard `ServerContext`. `maximumConnections` (64 by default) bounds live connections. `onListening` reports the bound endpoint.

To learn who made a call, pass the `ServerContext` to the node's `whoIs(_:)`. It reads the context's `remotePeer` and returns the calling device, its owner and the capabilities the tailnet policy grants it, or `nil` for a peer that is not a tailnet node:

```swift
func echo(request: Echo_EchoRequest, context: ServerContext) async throws -> Echo_EchoResponse {
    guard let caller = try await node.whoIs(context) else { throw RPCError(code: .permissionDenied, message: "") }
    return .with { $0.text = "\(caller.user.loginName): \(request.text)" }
}
```

`transportSecurity` takes a `TransportSecurity<NIOSSLContext>` from `TailscaleHTTPS` (import it to use the TLS cases): `.plaintext` (the default), `.managed(certificate)` for a running `ManagedCertificate`, or `.custom(context)` for a fixed `NIOSSLContext`. Run the managed certificate (`ManagedCertificate.run()`) in a sibling task; the transport waits for its first certificate before it starts listening.

Graceful shutdown uses the provider's `GOAWAY` and RPC draining. Cancelling `serve()` aborts and joins the transport's connections.

The drain has no deadline of its own. The transport turns off the provider's connection idle, age and grace timers, so a long-running or streaming RPC keeps `serve()` running after `beginGracefulShutdown()` until the RPC ends, even when it occupies every connection worker. The host chooses the bound by cancelling `serve()`: in a Service Lifecycle `ServiceGroup`, set `ServiceGroupConfiguration.maximumGracefulShutdownDuration`, which cancels the services still running when it expires.

## Call

`TailscaleNode.withGRPCClient(to:port:on:…)` opens one connection and lends a normal `GRPCClient<HTTP2ClientTransport.WrappedChannel>` to its closure. Construct the generated client inside the scope:

```swift
try await node.withGRPCClient(to: "grpc-echo", port: 8098, on: loops) { grpc in
    let client = Example_Echo.Client(wrapping: grpc)
    let response = try await client.unary(request)
    // Use the ordinary generated response.
}
```

The hostname overload resolves through the node's embedded MagicDNS, never the host resolver. It keeps the name as the HTTP/2 `:authority`. With TLS, a DNS name is also sent as SNI and verified; a numeric address omits SNI and NIOSSL verifies the certificate against the peer address. The endpoint overload takes an explicit `serverHostname:` for TLS and defaults the authority to that name or the numeric endpoint. An authority you set in the configuration is always kept.

The client is a single connection with no pooling, load balancing or transparent reconnection; enter a new scope to reconnect. This matches the provider's wrapped-channel contract.

## Ownership

Both APIs need a running node and an event-loop group that you own and shut down. Neither type stops them. Each TCP stream stays borrowed inside its socket scope, and the bridge's send and receive tasks are joined before the scope returns.

When the node restarts its network services (a node-key regeneration or `logout()`), the transport's listener ends with `NodeError.restarted` and the gRPC server stops; start a new server with a new transport. The Hummingbird, Vapor and SSH servers listen again by themselves.

## Examples

The example servers in `../swift-tailscale-examples/shared` serve a generated `demo.Counter` service through ``TailnetServerTransport`` with a managed certificate, and their SSH `peer` and `sync` commands call the other server with `withGRPCClient` over TLS. `Validation/CodeGeneration` reproduces that generated code.
