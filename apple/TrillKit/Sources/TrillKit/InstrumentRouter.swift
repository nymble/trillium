// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Instrument router (docs/instrument-router.md): where MIDI from each
// source goes. Sources are the board's own instrument MIDI (port 1),
// app-generated MIDI (the instrument view) and the phone sensors screen.
// Destinations are the "Trillium Instrument" virtual source (with its
// direct sends, AppMIDISource), the local voice on this device, and remote
// devices (not available yet; routes to them are kept but never deliver).
//
// Each route passes everything, or keeps only some channels and message
// types. The default configuration sends app-generated MIDI to
// "Trillium Instrument" unchanged and nothing else, which is exactly what
// the app did before the router existed.
//
// Safety: a note that went to a destination always gets its note-off
// there, even if the route was changed or switched off in between, and a
// configuration change ends notes a destination no longer receives. All
// Sound Off / All Notes Off (CC120, CC123) pass on every route that takes
// that channel, whatever the message-type filter. System messages (0xF0
// and up) are never routed. No CoreMIDI import: tested on Linux too.

import Foundation

/// Where routed MIDI comes from.
public enum RouteSource: String, Codable, CaseIterable, Sendable {
    /// The board's own instrument MIDI (port 1, USB or Bluetooth).
    case board
    /// App-generated MIDI from the instrument view (strikes from telemetry).
    case appGenerated
    /// The phone sensors screen (tilt, shake, touch).
    case phoneSensors

    public var title: String {
        switch self {
        case .board: return "Board gestures"
        case .appGenerated: return "App-generated MIDI"
        case .phoneSensors: return "Phone sensors"
        }
    }
}

/// Where routed MIDI goes.
public enum RouteDestination: String, Codable, CaseIterable, Sendable {
    /// The "Trillium Instrument" virtual source and its direct sends.
    case appSource
    /// The bell voice played on this device.
    case localVoice
    /// T-Base, ZPOD and other remote devices. Not available yet: routes are
    /// kept but deliver nothing.
    case remote

    public var title: String {
        switch self {
        case .appSource: return "Trillium Instrument"
        case .localVoice: return "This device"
        case .remote: return "Remote devices"
        }
    }

    /// Delivers messages in this version.
    public var isAvailable: Bool { self != .remote }
}

/// MIDI channel voice message types a route can keep.
public struct MessageKinds: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// Note on, note off and polyphonic pressure.
    public static let notes = MessageKinds(rawValue: 1 << 0)
    public static let controllers = MessageKinds(rawValue: 1 << 1)
    public static let program = MessageKinds(rawValue: 1 << 2)
    public static let bend = MessageKinds(rawValue: 1 << 3)
    /// Channel pressure.
    public static let pressure = MessageKinds(rawValue: 1 << 4)
    public static let all: MessageKinds = [.notes, .controllers, .program, .bend, .pressure]

    public static let named: [(MessageKinds, String)] = [
        (.notes, "Notes"), (.controllers, "Controllers"), (.program, "Program"),
        (.bend, "Pitch bend"), (.pressure, "Pressure"),
    ]

    /// Type of a channel voice message by its status byte; nil for system
    /// messages and data bytes.
    public static func of(status s: UInt8) -> MessageKinds? {
        switch s & 0xF0 {
        case 0x80, 0x90, 0xA0: return .notes
        case 0xB0: return .controllers
        case 0xC0: return .program
        case 0xD0: return .pressure
        case 0xE0: return .bend
        default: return nil
        }
    }
}

/// One route: a source, a destination, and what it lets through.
public struct InstrumentRoute: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var source: RouteSource
    public var destination: RouteDestination
    public var enabled: Bool
    /// Pass every channel voice message unchanged. When false, only
    /// `channels` and `kinds` are kept.
    public var passAll: Bool
    /// Bit n = channel n (0…15) is kept. Used when `passAll` is false.
    public var channels: UInt16
    /// Message types kept. Used when `passAll` is false.
    public var kinds: MessageKinds

    public static let allChannels: UInt16 = 0xFFFF

    public init(source: RouteSource, destination: RouteDestination, enabled: Bool,
                passAll: Bool = true, channels: UInt16 = InstrumentRoute.allChannels, kinds: MessageKinds = .all) {
        id = "\(source.rawValue)->\(destination.rawValue)"
        self.source = source
        self.destination = destination
        self.enabled = enabled
        self.passAll = passAll
        self.channels = channels
        self.kinds = kinds
    }

    public func keepsChannel(_ ch: Int) -> Bool {
        passAll || ((0...15).contains(ch) && channels & (1 << UInt16(ch)) != 0)
    }

    /// True if this route lets `bytes` through (ignoring note bookkeeping).
    public func accepts(_ bytes: [UInt8]) -> Bool {
        guard enabled, let s = bytes.first, let kind = MessageKinds.of(status: s) else { return false }
        guard keepsChannel(Int(s & 0x0F)) else { return false }
        if passAll { return true }
        if kind == .controllers, bytes.count > 1, bytes[1] == 120 || bytes[1] == 123 { return true }
        return kinds.contains(kind)
    }
}

/// All routes, one per source and destination pair.
public struct RouterConfig: Codable, Equatable, Sendable {
    public var routes: [InstrumentRoute]

    public init(routes: [InstrumentRoute]) { self.routes = Self.complete(routes) }

    /// Today's behaviour: app-generated MIDI goes to "Trillium Instrument"
    /// unchanged; nothing else is routed anywhere. The phone sensors screen
    /// (new) plays the local voice when it is used.
    public static let `default` = RouterConfig(routes: [
        InstrumentRoute(source: .appGenerated, destination: .appSource, enabled: true),
        InstrumentRoute(source: .phoneSensors, destination: .localVoice, enabled: true),
    ])

    /// Every source × destination pair once, in a fixed order; missing pairs
    /// are added switched off, duplicates keep the first.
    static func complete(_ routes: [InstrumentRoute]) -> [InstrumentRoute] {
        var out: [InstrumentRoute] = []
        for s in RouteSource.allCases {
            for d in RouteDestination.allCases {
                var r = routes.first { $0.source == s && $0.destination == d }
                    ?? InstrumentRoute(source: s, destination: d, enabled: false)
                r.id = "\(s.rawValue)->\(d.rawValue)"
                out.append(r)
            }
        }
        return out
    }

    public func route(_ s: RouteSource, _ d: RouteDestination) -> InstrumentRoute {
        routes.first { $0.source == s && $0.destination == d }
            ?? InstrumentRoute(source: s, destination: d, enabled: false)
    }

    public mutating func update(_ r: InstrumentRoute) {
        if let i = routes.firstIndex(where: { $0.source == r.source && $0.destination == r.destination }) {
            routes[i] = r
        }
    }

    /// Destinations that receive anything from `s`.
    public func destinations(from s: RouteSource) -> [RouteDestination] {
        routes.filter { $0.source == s && $0.enabled }.map(\.destination)
    }

    /// True if any enabled route goes to `d`.
    public func uses(_ d: RouteDestination) -> Bool { routes.contains { $0.destination == d && $0.enabled } }

    /// True if any enabled route starts at `s`.
    public func listens(to s: RouteSource) -> Bool { routes.contains { $0.source == s && $0.enabled } }
}

/// Thread-safe router: applies the configuration and keeps note bookkeeping
/// so every note sent to a destination ends there.
public final class InstrumentRouter: @unchecked Sendable {
    /// One message for one destination.
    public struct Delivery: Equatable, Sendable {
        public let destination: RouteDestination
        public let bytes: [UInt8]
        public init(_ destination: RouteDestination, _ bytes: [UInt8]) {
            self.destination = destination
            self.bytes = bytes
        }
    }

    private struct NoteKey: Hashable {
        let source: RouteSource
        let destination: RouteDestination
        let channel: UInt8
        let note: UInt8
    }

    private let lock = NSLock()
    private var cfg: RouterConfig
    private var sounding = Set<NoteKey>()

    public init(config: RouterConfig = .default) { cfg = config }

    public var config: RouterConfig {
        lock.lock(); defer { lock.unlock() }; return cfg
    }

    /// Replace the configuration. Returns note-offs for notes that were
    /// sounding on a destination that no longer receives them; deliver them.
    @discardableResult
    public func setConfig(_ new: RouterConfig) -> [Delivery] {
        lock.lock(); defer { lock.unlock() }
        cfg = new
        var out: [Delivery] = []
        for k in sounding.sorted(by: Self.order) {
            let r = new.route(k.source, k.destination)
            if !r.accepts([0x90 | k.channel, k.note, 1]) {
                out.append(Delivery(k.destination, [0x80 | k.channel, k.note, 0]))
                sounding.remove(k)
            }
        }
        return out
    }

    /// Where `bytes` (one complete MIDI 1.0 message) from `source` goes,
    /// in destination order.
    public func route(_ bytes: [UInt8], from source: RouteSource) -> [Delivery] {
        guard bytes.count >= 2, let s = bytes.first, s >= 0x80, s < 0xF0 else { return [] }
        let ch = s & 0x0F
        let type = s & 0xF0
        let isOn = type == 0x90 && bytes.count > 2 && bytes[2] > 0
        let isOff = type == 0x80 || (type == 0x90 && (bytes.count < 3 || bytes[2] == 0))
        let isAllOff = type == 0xB0 && (bytes[1] == 120 || bytes[1] == 123)
        lock.lock(); defer { lock.unlock() }
        var out: [Delivery] = []
        for d in RouteDestination.allCases {
            let r = cfg.route(source, d)
            if isOff {
                // A note-off goes wherever its note-on went, even if the
                // route has changed since.
                let k = NoteKey(source: source, destination: d, channel: ch, note: bytes[1] & 0x7F)
                if sounding.remove(k) != nil || r.accepts(bytes) { out.append(Delivery(d, bytes)) }
                continue
            }
            guard r.accepts(bytes) else { continue }
            if isOn { sounding.insert(NoteKey(source: source, destination: d, channel: ch, note: bytes[1] & 0x7F)) }
            if isAllOff { sounding = sounding.filter { !($0.source == source && $0.destination == d && $0.channel == ch) } }
            out.append(Delivery(d, bytes))
        }
        return out
    }

    /// Notes from `source` sounding now, per destination (for tests and the UI).
    public func soundingCount(from source: RouteSource? = nil) -> Int {
        lock.lock(); defer { lock.unlock() }
        return sounding.filter { source == nil || $0.source == source }.count
    }

    /// Note-offs for every sounding note from `source` (or all sources), and
    /// forget them. Used when a source goes away (screen closed, board unplugged).
    public func endNotes(from source: RouteSource? = nil) -> [Delivery] {
        lock.lock(); defer { lock.unlock() }
        let keys = sounding.filter { source == nil || $0.source == source }.sorted(by: Self.order)
        sounding.subtract(keys)
        return keys.map { Delivery($0.destination, [0x80 | $0.channel, $0.note, 0]) }
    }

    private static func order(_ a: NoteKey, _ b: NoteKey) -> Bool {
        (a.source.rawValue, a.destination.rawValue, a.channel, a.note)
            < (b.source.rawValue, b.destination.rawValue, b.channel, b.note)
    }
}

/// The saved router configuration.
public struct RouterPreference {
    public static let key = "instrumentRouter.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var config: RouterConfig {
        get {
            guard let d = defaults.data(forKey: Self.key),
                  let c = try? JSONDecoder().decode(RouterConfig.self, from: d) else { return .default }
            return RouterConfig(routes: c.routes)
        }
        nonmutating set {
            if let d = try? JSONEncoder().encode(newValue) { defaults.set(d, forKey: Self.key) }
        }
    }
}

extension MIDIMessage {
    /// MIDI 1.0 bytes of a channel voice message; nil for anything else.
    public var channelVoiceBytes: [UInt8]? {
        switch self {
        case let .noteOn(c, k, v): return [0x90 | (c & 0x0F), k & 0x7F, v & 0x7F]
        case let .noteOff(c, k, v): return [0x80 | (c & 0x0F), k & 0x7F, v & 0x7F]
        case let .polyPressure(c, k, v): return [0xA0 | (c & 0x0F), k & 0x7F, v & 0x7F]
        case let .controlChange(c, n, v): return [0xB0 | (c & 0x0F), n & 0x7F, v & 0x7F]
        case let .programChange(c, p): return [0xC0 | (c & 0x0F), p & 0x7F]
        case let .channelPressure(c, v): return [0xD0 | (c & 0x0F), v & 0x7F]
        case let .pitchBend(c, v): return [0xE0 | (c & 0x0F), UInt8(v & 0x7F), UInt8((v >> 7) & 0x7F)]
        default: return nil
        }
    }
}
