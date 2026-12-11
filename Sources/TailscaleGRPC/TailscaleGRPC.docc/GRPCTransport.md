# The gRPC transport over userspace TCP

How accepted tailnet streams become gRPC HTTP/2 connections, and the provider behaviors the adapter corrects without patching the provider.

## Overview

gRPC's NIO transport normally owns sockets. Here every connection is a noncopyable `TCPStream` borrowed from a node socket scope. The `TailscaleNIO` channel bridge (`TCPChannelBridge`) wraps the stream in a NIO channel, configures the protocol pipeline before the channel is activated or receives input, and joins its send and receive tasks before the scope returns. The bridge bounds pending writes. HTTP/2 flow control and gRPC message limits are separate bounds; none of them limits a message the application built in advance.

On the client side the configured channel is handed to the provider's `HTTP2ClientTransport.WrappedChannel`. On the server side ``TailnetServerTransport`` plugs a small socketless listener channel into the provider's `HTTP2ServerTransport.Custom` and `ListenerFactory` APIs.

## Server listener

- A fixed number of accept workers (`maximumConnections`) bounds live TCP scopes and pending publications.
- A worker publishes each new connection to the provider's async listener and waits for that publication before accepting another connection.
- Publication follows NIO read demand. When the provider's consumer stalls, publication stops at its queue watermark, resumes when consumption restarts, and fails every waiting publication on shutdown. Without this, peers that connect and disconnect quickly could leave an unbounded number of closed entries in the provider's queue.
- The provider's quiescing handler sees each connection before the async listener receives its configured HTTP/2 form, so graceful shutdown reaches every connection.
- A `Mutex` publishes the transport's lifecycle state; channel pipeline state stays on its event loop. No unstructured task is created.

## Provider timers and failed establishment

The adapter owns no timers and disables the provider's optional ones:

| Side | Disabled | Still active |
| --- | --- | --- |
| Client | Idle time, keepalive, flush coalescing | RPC deadlines |
| Server | Idle time, maximum age, grace time, flush coalescing | The server keepalive timer, which the provider's public configuration cannot disable |

The provider's `ServerConnectionManagementHandler` releases its keepalive timer references only in `channelInactive`; its `handlerRemoved` just clears its context. A partially configured connection can be removed before it is ever activated, which would leave the timer cycle alive. `EstablishmentCleanup` supplies the missing terminal event when a pipeline is removed without having become inactive, and forwards the single inactive event of a normal connection unchanged. It is installed directly after NIO's `NIOHTTP2Handler`, because that handler consumes inactivity before activation; placed earlier, the cleanup does not reach gRPC's timer owner.

## End of stream

Both sides disable remote half-closure, so a TCP EOF closes the HTTP/2 connection, as the provider's socket transports do. HTTP/2 stream half-closure stays provider-owned. With the bridge's generic half-close default, the server stalled during shutdown after a client scope returned.

## Peer addresses

NIO's numeric `SocketAddress` initializer leaves the `host` label empty, and gRPC reads that label for peer context. The bridge is created with a package option that fills `host` with the numeric address, without a DNS lookup.

## TLS

Callers supply NIOSSL contexts through `TransportSecurity`; trust and hostname verification follow those contexts. The adapter adds three handlers:

- `TLSApplicationProtocol` closes the connection with an `unavailable` error unless the handshake negotiated ALPN `h2`, on both client and server.
- `TLSFlushBoundary` flushes every 16 KiB. TLS buffers plaintext until a flush, which hides queued bytes from channel writability; a 1 MiB response against the normal 8 MiB client receive window otherwise exceeded the bridge's write limit. Flushing lets HTTP/2 see the bridge's backpressure without raising transport limits or changing flow-control windows.
- `TLSRequestScheme` rewrites the `:scheme` pseudo-header to `https` on TLS client streams, because `WrappedChannel` (through 2.13.1) always sends `http`. It rebuilds the header block to keep pseudo-header order and HPACK indexing; ordinary replacement would append the pseudo-header after regular metadata, which NIOHTTP2 rejects. Trailers are unchanged. An upstream configurable scheme would make this handler unnecessary.

As in the Hummingbird adapter, `TLSShutdownObserver` lets NIOSSL complete an orderly shutdown, and the bridge's close still delivers the final encrypted alert, like a socket close.

## Reference behavior

tailscale-rs has no gRPC adapter or gRPC tests to port. This is an approved application integration built on the same userspace TCP boundary as the Rust Axum listener, and its tests are project-authored. Protocol behavior is the gRPC provider's.
