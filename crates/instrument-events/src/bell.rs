// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//! [`Mode::Bell`](crate::Mode::Bell): one simple instrument tuned for
//! controllable playing. Self-contained: nothing here runs in any other
//! mode, and no other mode reads this state.
//!
//! * **Selection.** Roll picks one of [`ZONES`] notes. Zones are
//!   [`ZONE_DEG`] wide and the middle zone is centred on level, so the
//!   resting pose sits in the middle of a note, never on an edge. Leaving a
//!   zone needs [`HYSTERESIS_DEG`] past its edge (a 6° band where the old
//!   note holds). Beyond the outer edges the end notes keep playing. While
//!   the board is pitched past [`PITCH_HOLD_DEG`] roll is ill-conditioned,
//!   so the selection holds.
//! * **Latch.** A strike plays the note that was selected [`LATCH_US`]
//!   before its onset, so the wrist movement of the strike itself cannot
//!   change the note.
//! * **Strike.** The high-passed acceleration magnitude crosses the
//!   threshold (onset), the peak is tracked for up to [`PEAK_WINDOW_US`]
//!   (or until the signal falls below half the peak), and the note fires
//!   with a velocity taken from that peak. The detector re-arms once the
//!   signal falls below [`REARM_FRACTION`] of the threshold and the minimum
//!   interval has passed, which rejects rebounds and ringing.
//! * **Rebound.** For [`REBOUND_HOLD_US`] after a strike an onset must
//!   reach [`REBOUND_FRACTION`] of that strike's peak, then the bar falls
//!   to the plain threshold by [`REBOUND_END_US`]. A hand-held strike
//!   often has a second, smaller bump when the wrist stops the board; it
//!   used to play a second note (often a different one, as the board had
//!   rolled), which sounded like a chord with a ringing patch.
//! * **Guard.** An onset while the board is rolling faster than
//!   [`SELECT_GUARD_DPS`] is a selection move, not a strike.
//! * **Mute.** Face down (|roll| past [`MUTE_ON_DEG`]) ends the note and
//!   silences strikes until the board is back within [`MUTE_OFF_DEG`].

use libm::powf;

/// Notes in the instrument (scale steps 0..ZONES from the base note).
pub const ZONES: usize = 5;
/// Width of one note zone in roll, degrees.
pub const ZONE_DEG: f32 = 14.0;
/// How far past a zone edge roll must go before the note changes, degrees.
pub const HYSTERESIS_DEG: f32 = 3.0;
/// Above this |pitch| the selection holds (roll is ill-conditioned).
pub const PITCH_HOLD_DEG: f32 = 50.0;
/// |Roll| beyond which the board counts as face down (mute).
pub const MUTE_ON_DEG: f32 = 120.0;
/// |Roll| below which a muted board plays again.
pub const MUTE_OFF_DEG: f32 = 60.0;
/// A strike plays the zone selected this long before its onset.
pub const LATCH_US: u32 = 30_000;
/// Longest wait for the impact peak after the onset.
pub const PEAK_WINDOW_US: u32 = 4_000;
/// Re-arm once the signal is below this fraction of the threshold.
pub const REARM_FRACTION: f32 = 0.5;
/// Fraction of the last strike's peak a new onset needs during the hold.
pub const REBOUND_FRACTION: f32 = 0.5;
/// Full rebound bar for this long after a strike's onset, µs.
pub const REBOUND_HOLD_US: u32 = 120_000;
/// The rebound bar has fallen to the plain threshold by then, µs.
pub const REBOUND_END_US: u32 = 250_000;
/// Roll rate (deg/s) on the sample before the onset above which the onset
/// is a selection move.
pub const SELECT_GUARD_DPS: f32 = 400.0;
/// Velocity curve exponent (below 1: soft strikes get more resolution).
pub const VELOCITY_CURVE: f32 = 0.6;

/// One IMU frame as the instrument sees it.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    /// Roll relative to the orientation zero, degrees.
    pub roll_deg: f32,
    /// Pitch relative to the orientation zero, degrees.
    pub pitch_deg: f32,
    /// Roll in the IMU's own frame, degrees (face-down detection).
    pub raw_roll_deg: f32,
    /// High-passed acceleration magnitude, g.
    pub accel_hp_g: f32,
    /// Roll rate (gyro X), deg/s.
    pub roll_rate_dps: f32,
}

/// Detector settings taken from the engine configuration.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tuning {
    /// Onset threshold, g.
    pub threshold_g: f32,
    /// Peak above the threshold giving velocity 127, g.
    pub full_g: f32,
    /// Minimum time between two strikes, µs.
    pub min_interval_us: u32,
    /// Velocity at the threshold.
    pub velocity_min: u8,
}

/// What one frame produced.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Event {
    /// Play scale step `zone` at `velocity`.
    Strike {
        /// Selected zone (0 = lowest note).
        zone: usize,
        /// MIDI velocity 1..=127.
        velocity: u8,
    },
    /// The board was turned face down: end the sounding note.
    Mute,
}

/// Counters for the usability test.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BellStats {
    /// Strikes that played a note.
    pub strikes: u32,
    /// Onsets rejected as selection moves (roll too fast).
    pub guarded: u32,
    /// Onsets ignored while muted.
    pub muted: u32,
    /// Strikes whose note came from the latch (zone changed just before).
    pub latched: u32,
    /// Zone changes.
    pub zone_changes: u32,
    /// Onsets below the rebound bar after a strike (not played).
    pub rebounds: u32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Detector {
    Armed,
    Peak { t0: u32, peak: f32, zone: usize },
    Refractory { t0: u32 },
}

/// Instrument state.
#[derive(Clone, Copy, Debug)]
pub struct Bell {
    zone: Option<usize>,
    prev_zone: Option<usize>,
    changed_at: u32,
    muted: bool,
    last_roll_rate: f32,
    detector: Detector,
    /// Onset time and peak of the last strike that played.
    last_strike: Option<(u32, f32)>,
    prev_hp: f32,
    stats: BellStats,
}

impl Default for Bell {
    fn default() -> Self {
        Self::new()
    }
}

/// Zone for `roll` from scratch (nearest centre).
pub fn zone_for(roll_deg: f32) -> usize {
    let half = (ZONES / 2) as f32;
    let k = libm::roundf(roll_deg / ZONE_DEG + half);
    k.clamp(0.0, (ZONES - 1) as f32) as usize
}

/// Roll range (lower, upper edge) of zone `z`, degrees; the outer zones are
/// open-ended.
pub fn zone_edges(z: usize) -> (f32, f32) {
    let c = (z as f32 - (ZONES / 2) as f32) * ZONE_DEG;
    let lo = if z == 0 {
        f32::NEG_INFINITY
    } else {
        c - ZONE_DEG / 2.0
    };
    let hi = if z + 1 >= ZONES {
        f32::INFINITY
    } else {
        c + ZONE_DEG / 2.0
    };
    (lo, hi)
}

/// Velocity for an impact `peak_g` (high-passed g) under `tuning`.
pub fn velocity(peak_g: f32, tuning: &Tuning) -> u8 {
    let x = ((peak_g - tuning.threshold_g) / tuning.full_g.max(0.1)).clamp(0.0, 1.0);
    let vmin = f32::from(tuning.velocity_min.clamp(1, 127));
    let v = vmin + (127.0 - vmin) * powf(x, VELOCITY_CURVE);
    ((v + 0.5) as u8).clamp(1, 127)
}

impl Bell {
    /// Fresh state: no selection, detector armed, not muted.
    pub const fn new() -> Self {
        Self {
            zone: None,
            prev_zone: None,
            changed_at: 0,
            muted: false,
            last_roll_rate: 0.0,
            detector: Detector::Armed,
            last_strike: None,
            prev_hp: 0.0,
            stats: BellStats {
                strikes: 0,
                guarded: 0,
                muted: 0,
                latched: 0,
                zone_changes: 0,
                rebounds: 0,
            },
        }
    }

    /// Forget selection and detector state (keeps the counters).
    pub fn reset(&mut self) {
        let stats = self.stats;
        *self = Self::new();
        self.stats = stats;
    }

    /// Current zone.
    pub fn zone(&self) -> Option<usize> {
        self.zone
    }

    /// Face down.
    pub fn is_muted(&self) -> bool {
        self.muted
    }

    /// Counters.
    pub fn stats(&self) -> BellStats {
        self.stats
    }

    /// Zone a strike with onset at `t0` plays.
    fn latched(&mut self, t0: u32) -> Option<usize> {
        if self.prev_zone.is_some() && t0.wrapping_sub(self.changed_at) < LATCH_US {
            self.stats.latched = self.stats.latched.wrapping_add(1);
            self.prev_zone
        } else {
            self.zone
        }
    }

    /// Smallest onset accepted at `t` after the last strike, g (0 when
    /// there is no rebound bar).
    pub fn rebound_bar(&self, t: u32) -> f32 {
        let Some((t0, peak)) = self.last_strike else {
            return 0.0;
        };
        let dt = t.wrapping_sub(t0);
        let full = REBOUND_FRACTION * peak;
        if dt < REBOUND_HOLD_US {
            full
        } else if dt < REBOUND_END_US {
            full * (REBOUND_END_US - dt) as f32 / (REBOUND_END_US - REBOUND_HOLD_US) as f32
        } else {
            0.0
        }
    }

    fn select(&mut self, t: u32, i: &Input) {
        if i.pitch_deg.abs() > PITCH_HOLD_DEG && self.zone.is_some() {
            return;
        }
        let next = match self.zone {
            Some(z) => {
                let (lo, hi) = zone_edges(z);
                if i.roll_deg >= lo - HYSTERESIS_DEG && i.roll_deg <= hi + HYSTERESIS_DEG {
                    z
                } else {
                    zone_for(i.roll_deg)
                }
            }
            None => zone_for(i.roll_deg),
        };
        if self.zone != Some(next) {
            if self.zone.is_some() {
                self.stats.zone_changes = self.stats.zone_changes.wrapping_add(1);
            }
            self.prev_zone = self.zone;
            self.zone = Some(next);
            self.changed_at = t;
        }
    }

    /// Feed one frame. `armed` is false until the gyro is calibrated and
    /// settled; selection still follows the board meanwhile.
    pub fn update(&mut self, t: u32, i: &Input, tuning: &Tuning, armed: bool) -> Option<Event> {
        let mut event = None;
        let face_down = i.raw_roll_deg.abs();
        if !self.muted && face_down > MUTE_ON_DEG {
            self.muted = true;
            event = Some(Event::Mute);
        } else if self.muted && face_down < MUTE_OFF_DEG {
            self.muted = false;
        }
        if !self.muted {
            self.select(t, i);
        }
        let thr = tuning.threshold_g;
        let hp = i.accel_hp_g;
        let rate_before = self.last_roll_rate;
        self.last_roll_rate = i.roll_rate_dps;
        let hp_before = self.prev_hp;
        self.prev_hp = hp;
        if let Some((t0, _)) = self.last_strike {
            if t.wrapping_sub(t0) >= REBOUND_END_US {
                self.last_strike = None;
            }
        }
        match self.detector {
            Detector::Armed => {
                let bar = self.rebound_bar(t);
                if hp >= thr && hp < bar {
                    if hp_before < thr {
                        self.stats.rebounds = self.stats.rebounds.wrapping_add(1);
                    }
                } else if hp >= thr {
                    if !armed {
                        self.detector = Detector::Refractory { t0: t };
                    } else if self.muted {
                        self.stats.muted = self.stats.muted.wrapping_add(1);
                        self.detector = Detector::Refractory { t0: t };
                    } else if rate_before.abs() > SELECT_GUARD_DPS {
                        self.stats.guarded = self.stats.guarded.wrapping_add(1);
                        self.detector = Detector::Refractory { t0: t };
                    } else if let Some(zone) = self.latched(t) {
                        self.detector = Detector::Peak {
                            t0: t,
                            peak: hp,
                            zone,
                        };
                    } else {
                        self.detector = Detector::Refractory { t0: t };
                    }
                }
            }
            Detector::Peak { t0, peak, zone } => {
                let peak = peak.max(hp);
                if t.wrapping_sub(t0) >= PEAK_WINDOW_US || hp < 0.5 * peak {
                    self.detector = Detector::Refractory { t0 };
                    if !self.muted {
                        self.last_strike = Some((t0, peak));
                        self.stats.strikes = self.stats.strikes.wrapping_add(1);
                        event = Some(Event::Strike {
                            zone,
                            velocity: velocity(peak, tuning),
                        });
                    }
                } else {
                    self.detector = Detector::Peak { t0, peak, zone };
                }
            }
            Detector::Refractory { t0 } => {
                if t.wrapping_sub(t0) >= tuning.min_interval_us && hp < REARM_FRACTION * thr {
                    self.detector = Detector::Armed;
                }
            }
        }
        event
    }
}
