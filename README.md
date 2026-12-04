# swift-tailscale-grpc

Run generated gRPC Swift 2 clients and servers over tailnet TCP. [Getting started](Sources/TailscaleGRPC/TailscaleGRPC.docc/GRPCGettingStarted.md).

Requires Swift 6.4 or newer. The package declares Apple 26+. With the package checkouts side by side, add this directory as a local SwiftPM dependency and select the `TailscaleGRPC` product.

Run `make docs` in this directory for the public DocC archive or `make docs-contributor` to include package declarations. Both use the sibling core checkout’s documentation runner. Set `DOCS_TOOL` if it lives elsewhere. Archives go under `.build/docs/consumer` and `.build/docs/contributor`. Use `ARGS="--analyze"` for DocC analysis or `ARGS="--dependency /path/Module.doccarchive"` to supply an external archive.

[Third-party notices](THIRD-PARTY-NOTICES.md)
