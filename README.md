# swift-tailscale-grpc

[![Swift version compatibility](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fhiimtmac%2Fswift-tailscale-grpc%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/hiimtmac/swift-tailscale-grpc)
[![Platform compatibility](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fhiimtmac%2Fswift-tailscale-grpc%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/hiimtmac/swift-tailscale-grpc)

Run generated gRPC Swift 2 clients and servers over tailnet TCP. [Getting started](Sources/TailscaleGRPC/TailscaleGRPC.docc/GRPCGettingStarted.md).

## At a glance

gRPC Swift's `hello-world` example, moved from loopback TCP onto the tailnet. The generated code and the `Greeter` service stay as they are; only the transport changes. Set `TS_AUTHKEY` to an [auth key](https://login.tailscale.com/admin/settings/keys) and run it.

The server joins your tailnet as `greeter`:

```diff
+import NIOPosix
+import Tailscale
+import TailscaleGRPC
+
+let node = try TailscaleNode(configuration: .init(hostname: "greeter"), authKey: NodeConfiguration.authKey())
+async let _ = node.run()
 let server = GRPCServer(
-  transport: .http2NIOPosix(
-    address: .ipv4(host: "127.0.0.1", port: 31415),
-    transportSecurity: .plaintext
-  ),
+  transport: TailnetServerTransport(
+    node: node,
+    at: .init(address: try await node.ipv4Address(), port: 31415),
+    on: MultiThreadedEventLoopGroup.singleton
+  ),
   services: [Greeter()]
 )
 try await server.serve()
```

The client, on another node, reaches it by its MagicDNS name:

```diff
-try await withGRPCClient(
-  transport: .http2NIOPosix(
-    target: .dns(host: "localhost", port: 31415),
-    transportSecurity: .plaintext
-  )
-) { client in
+let node = try TailscaleNode(authKey: NodeConfiguration.authKey())
+async let _ = node.run()
+try await node.withGRPCClient(to: "greeter", port: 31415, on: MultiThreadedEventLoopGroup.singleton) { client in
   let greeter = Helloworld_Greeter.Client(wrapping: client)
   let reply = try await greeter.sayHello(.with { $0.name = "tailnet" })
   print(reply.message)
 }
```

This is the shortest path, with no error handling, shutdown, peer identity or TLS. [Getting started](Sources/TailscaleGRPC/TailscaleGRPC.docc/GRPCGettingStarted.md) covers each of those.

[Third-party notices](THIRD-PARTY-NOTICES.md)
