// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Connects the instrument router to the places MIDI actually goes. Each
// destination has a sink (a closure); a destination without a sink drops
// what is routed to it, like a switched-off output. Thread-safe: sources
// call `send` from the CoreMIDI thread, the motion queue or the main
// thread. No Apple framework: tested on Linux too.

import Foundation

public final class RoutedOutput: @unchecked Sendable {
    public typealias Sink = ([UInt8]) -> Void

    public let router: InstrumentRouter
    private let lock = NSLock()
    private var sinks: [RouteDestination: Sink] = [:]

    public init(config: RouterConfig = .default) { router = InstrumentRouter(config: config) }

    public var config: RouterConfig { router.config }

    /// Set or clear the sink for a destination.
    public func setSink(_ d: RouteDestination, _ sink: Sink?) {
        lock.lock(); sinks[d] = sink; lock.unlock()
    }

    public func hasSink(_ d: RouteDestination) -> Bool {
        lock.lock(); defer { lock.unlock() }; return sinks[d] != nil
    }

    /// Route one message from `source` and deliver it.
    public func send(_ bytes: [UInt8], from source: RouteSource) {
        deliver(router.route(bytes, from: source))
    }

    /// New configuration; notes a destination no longer receives are ended there.
    public func setConfig(_ c: RouterConfig) {
        deliver(router.setConfig(c))
    }

    /// End every note from `source` (or all sources) where it is sounding.
    public func endNotes(from source: RouteSource? = nil) {
        deliver(router.endNotes(from: source))
    }

    private func deliver(_ ds: [InstrumentRouter.Delivery]) {
        guard !ds.isEmpty else { return }
        lock.lock(); let s = sinks; lock.unlock()
        for d in ds { s[d.destination]?(d.bytes) }
    }
}
