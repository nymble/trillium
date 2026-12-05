// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Instrument router state (docs/instrument-router.md): the saved routes,
// and the local voice ("This device"), which runs only while a route that
// can reach it is in use.

import Foundation
import TrillKit

extension AppModel {
    /// A route to the local voice can deliver right now.
    var localVoiceNeeded: Bool {
        let c = routerConfig
        return c.route(.board, .localVoice).enabled
            || (c.route(.appGenerated, .localVoice).enabled && instrumentMIDIOn)
            || (c.route(.phoneSensors, .localVoice).enabled && phoneSensorsVisible)
    }

    var localVoiceRunning: Bool {
        #if os(iOS)
        return keepAlive.isRunning && keepAlive.voiceSlot.current != nil
        #else
        return macVoice.isRunning && macVoice.slot.current != nil
        #endif
    }

    var localVoiceError: String? {
        #if os(iOS)
        return keepAlive.lastError
        #else
        return macVoice.lastError
        #endif
    }

    func updateRoute(_ r: InstrumentRoute) {
        var c = routerConfig
        c.update(r)
        setRouterConfig(c)
    }

    func setRouterConfig(_ c: RouterConfig) {
        routerConfig = c
        RouterPreference().config = c
        output.setConfig(c)
        updateLocalVoice()
    }

    func resetRouter() { setRouterConfig(.default) }

    /// Start or stop the local voice to match the routes and what is open.
    func updateLocalVoice() {
        let on = localVoiceNeeded
        #if os(iOS)
        let slot = keepAlive.voiceSlot
        keepAlive.setVoiceEnabled(on)
        keepAlive.setActive(appMIDISource != nil || on)
        #else
        let slot = macVoice.slot
        macVoice.setActive(on)
        #endif
        if on {
            output.setSink(.localVoice) { bytes in slot.handle(bytes) }
        } else {
            output.setSink(.localVoice, nil)
        }
        objectWillChange.send()
    }

    /// One note on the local voice, straight to it (not through the router).
    func playLocalVoiceTest() {
        #if os(iOS)
        let slot = keepAlive.voiceSlot
        #else
        let slot = macVoice.slot
        #endif
        slot.handle([0x90, 67, 100])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { slot.handle([0x80, 67, 0]) }
    }
}
