// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//! Mode 4 (bell, the one playable instrument): zone selection, strike
//! detection, velocity, latch, guard, mute, and proof that the other modes
//! are unaffected by the new input field. Synthetic IMU traces at the
//! firmware's 833 Hz.

use instrument_events::bell::{self, HYSTERESIS_DEG, PEAK_WINDOW_US, ZONE_DEG};
use instrument_events::{
    Axis, Config, Engine, MidiMessage, Mode, MotionSample, Scale, TouchSample,
};

/// 833 Hz sample period, µs.
const DT: u32 = 1_200;

fn bell_cfg() -> Config {
    Config {
        mode: Mode::Bell,
        scale: Scale::Pentatonic,
        base_note: 60,
        motion_enabled: false,
        tap_threshold_g: 0.5,
        tap_cooldown_us: 80_000,
        note_len_us: 600_000,
        velocity_min: 20,
        ..Config::default()
    }
}

/// C pentatonic from C4: C D E G A.
const NOTES: [u8; 5] = [60, 62, 64, 67, 69];

#[derive(Clone, Copy)]
struct Pose {
    pitch: f32,
    roll: f32,
    hp: f32,
    roll_rate: f32,
}

fn pose(roll: f32) -> Pose {
    Pose {
        pitch: 0.0,
        roll,
        hp: 0.0,
        roll_rate: 0.0,
    }
}

fn sample(p: Pose) -> MotionSample {
    MotionSample {
        calibrated: true,
        pitch_deg: p.pitch,
        roll_deg: p.roll,
        gyro_dps: [p.roll_rate, 0.0, 0.0],
        accel_hp_g: p.hp,
        ..Default::default()
    }
}

struct Rig {
    e: Engine,
    t: u32,
    out: Vec<(u32, MidiMessage)>,
}

impl Rig {
    /// Connected, calibrated and armed (past the 1 s arm time), at level.
    fn new(cfg: Config) -> Self {
        Self::at(cfg, 1_000)
    }

    fn at(cfg: Config, t0: u32) -> Self {
        let mut r = Rig {
            e: Engine::new(cfg),
            t: t0,
            out: Vec::new(),
        };
        r.e.connect(t0);
        r.hold(pose(0.0), 1_100_000);
        r.out.clear();
        r
    }

    fn step(&mut self, p: Pose) {
        self.t = self.t.wrapping_add(DT);
        self.e.motion(self.t, sample(p));
        self.e.tick(self.t);
        while let Some(m) = self.e.next_message(self.t) {
            self.out.push((self.t, m));
        }
    }

    fn hold(&mut self, p: Pose, dur_us: u32) {
        for _ in 0..dur_us / DT {
            self.step(p);
        }
    }

    /// An impact: half-sine of `peak_g` lasting `len_us`, at `roll`, then
    /// 100 ms of rest. Returns the onset time.
    fn strike(&mut self, roll: f32, peak_g: f32, len_us: u32) -> u32 {
        let n = (len_us / DT).max(1);
        let onset = self.t.wrapping_add(DT);
        for i in 0..n {
            let x = (i as f32 + 0.5) / n as f32 * core::f32::consts::PI;
            self.step(Pose {
                hp: peak_g * x.sin(),
                ..pose(roll)
            });
        }
        self.hold(pose(roll), 100_000);
        onset
    }

    fn take(&mut self) -> Vec<(u32, MidiMessage)> {
        core::mem::take(&mut self.out)
    }
}

fn ons(v: &[(u32, MidiMessage)]) -> Vec<(u32, u8, u8)> {
    v.iter()
        .filter_map(|(t, m)| match *m {
            MidiMessage::NoteOn { note, velocity, .. } => Some((*t, note, velocity)),
            _ => None,
        })
        .collect()
}

fn offs(v: &[(u32, MidiMessage)]) -> Vec<u8> {
    v.iter()
        .filter_map(|(_, m)| match *m {
            MidiMessage::NoteOff { note, .. } => Some(note),
            _ => None,
        })
        .collect()
}

/// Deterministic noise in −1..1 (xorshift).
struct Noise(u32);
impl Noise {
    fn next(&mut self) -> f32 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.0 = x;
        (x as f32 / u32::MAX as f32) * 2.0 - 1.0
    }
}

// ---- selection ----

#[test]
fn level_is_the_middle_of_the_middle_note() {
    let r = Rig::new(bell_cfg());
    assert_eq!(r.e.bell_zone(), Some(2));
    assert_eq!(bell::zone_edges(2), (-ZONE_DEG / 2.0, ZONE_DEG / 2.0));
    for (z, c) in [(0, -28.0), (1, -14.0), (2, 0.0), (3, 14.0), (4, 28.0)] {
        assert_eq!(bell::zone_for(c), z);
    }
    // Beyond the outer edges the end notes keep playing.
    assert_eq!(bell::zone_for(-80.0), 0);
    assert_eq!(bell::zone_for(80.0), 4);
}

#[test]
fn tremor_never_changes_the_note() {
    // 10 s at each zone centre with ±(H + W/2 − 0.5)° of hand tremor, well
    // above physiological tremor (≈1°): no zone change at all.
    let mut r = Rig::new(bell_cfg());
    let mut n = Noise(0x1234_5678);
    let amp = ZONE_DEG / 2.0 + HYSTERESIS_DEG - 0.5;
    for z in 0..5usize {
        let c = (z as f32 - 2.0) * ZONE_DEG;
        r.hold(pose(c), 200_000);
        assert_eq!(r.e.bell_zone(), Some(z));
        let before = r.e.bell_stats().zone_changes;
        for _ in 0..(10_000_000 / DT) {
            r.step(pose(c + amp * n.next()));
        }
        assert_eq!(r.e.bell_stats().zone_changes, before, "zone {z}");
        assert_eq!(r.e.bell_zone(), Some(z));
    }
    assert!(ons(&r.take()).is_empty(), "tilting alone never plays");
}

#[test]
fn hysteresis_band_is_three_degrees_each_side_of_an_edge() {
    let mut r = Rig::new(bell_cfg());
    let edge = ZONE_DEG / 2.0; // 7°
                               // Sweep up in 0.25° steps: the change happens at edge + H, not before.
    let mut up_at = None;
    let mut x = 0.0f32;
    while x <= 15.0 {
        r.step(pose(x));
        if up_at.is_none() && r.e.bell_zone() == Some(3) {
            up_at = Some(x);
        }
        x += 0.25;
    }
    let up = up_at.unwrap();
    assert!(
        up > edge + HYSTERESIS_DEG - 0.01 && up < edge + HYSTERESIS_DEG + 0.3,
        "{up}"
    );
    // Back down: holds zone 3 until edge − H.
    let mut down_at = None;
    while x >= -2.0 {
        r.step(pose(x));
        if down_at.is_none() && r.e.bell_zone() == Some(2) {
            down_at = Some(x);
        }
        x -= 0.25;
    }
    let down = down_at.unwrap();
    assert!(
        down < edge - HYSTERESIS_DEG + 0.01 && down > edge - HYSTERESIS_DEG - 0.3,
        "{down}"
    );
    // Dithering ±2.5° on the edge itself never flickers.
    let changes = r.e.bell_stats().zone_changes;
    let mut n = Noise(99);
    for _ in 0..5_000 {
        r.step(pose(edge + 2.5 * n.next()));
    }
    assert!(r.e.bell_stats().zone_changes - changes <= 1);
}

#[test]
fn steep_pitch_holds_the_selection() {
    let mut r = Rig::new(bell_cfg());
    r.hold(pose(14.0), 50_000);
    assert_eq!(r.e.bell_zone(), Some(3));
    for roll in [-30.0, 0.0, 30.0] {
        r.hold(
            Pose {
                pitch: 60.0,
                ..pose(roll)
            },
            50_000,
        );
        assert_eq!(r.e.bell_zone(), Some(3));
    }
}

// ---- strikes ----

#[test]
fn a_strike_plays_the_selected_note_within_the_peak_window() {
    let mut r = Rig::new(bell_cfg());
    for (z, note) in NOTES.iter().enumerate() {
        let roll = (z as f32 - 2.0) * ZONE_DEG;
        r.hold(pose(roll), 200_000);
        r.take();
        let onset = r.strike(roll, 2.0, 4_800);
        let v = ons(&r.take());
        assert_eq!(v.len(), 1, "zone {z}: {v:?}");
        assert_eq!(v[0].1, *note);
        // Detection latency: at most the peak window plus one sample.
        assert!(
            v[0].0.wrapping_sub(onset) <= PEAK_WINDOW_US + DT,
            "{}",
            v[0].0 - onset
        );
    }
}

#[test]
fn velocity_follows_the_impact_peak() {
    let mut last = 0u8;
    for peak in [0.6f32, 1.0, 1.5, 2.0, 3.0, 4.0] {
        let mut r = Rig::new(bell_cfg());
        r.strike(0.0, peak, 3_600);
        let v = ons(&r.take());
        assert_eq!(v.len(), 1);
        assert!(v[0].2 > last, "peak {peak}: {} <= {last}", v[0].2);
        last = v[0].2;
    }
    // Threshold + full scale gives 127; just over the threshold, near minimum.
    let t = bell::Tuning {
        threshold_g: 0.5,
        full_g: 3.0,
        min_interval_us: 80_000,
        velocity_min: 20,
    };
    assert_eq!(bell::velocity(3.5, &t), 127);
    assert_eq!(bell::velocity(9.0, &t), 127);
    assert_eq!(bell::velocity(0.5, &t), 20);
}

#[test]
fn rebound_and_ringing_do_not_retrigger() {
    // Impact, then ringing, then a rebound at 60 %, within 40 ms.
    let mut r2 = Rig::new(bell_cfg());
    let n = 3;
    for i in 0..n {
        let x = (i as f32 + 0.5) / n as f32 * core::f32::consts::PI;
        r2.step(Pose {
            hp: 2.0 * x.sin(),
            ..pose(0.0)
        });
    }
    // Ringing that never drops below the re-arm level for 30 ms...
    for i in 0..25 {
        r2.step(Pose {
            hp: if i % 2 == 0 { 0.8 } else { 0.3 },
            ..pose(0.0)
        });
    }
    // ...and a 60 % rebound.
    r2.strike(0.0, 1.2, 2_400);
    assert_eq!(ons(&r2.take()).len(), 1);
}

/// Never two Bell notes at once: every note on comes after the previous
/// note's off.
fn assert_monophonic(v: &[(u32, MidiMessage)]) {
    let mut sounding: Option<u8> = None;
    for (t, m) in v {
        match *m {
            MidiMessage::NoteOn { note, .. } => {
                assert!(
                    sounding.is_none(),
                    "note {note} on at {t} while {sounding:?} sounds"
                );
                sounding = Some(note);
            }
            MidiMessage::NoteOff { note, .. } => {
                assert_eq!(sounding, Some(note), "off for a note that is not sounding");
                sounding = None;
            }
            _ => {}
        }
    }
}

#[test]
fn wrist_rebound_after_a_hard_strike_plays_one_note() {
    // A hard hand-held strike, the board rolls on into the next zone, and
    // the wrist stopping it gives a second, smaller bump ~145 ms after the
    // onset. That bump used to play a second (different) note.
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 3.0, 3_600);
    r.hold(pose(12.0), 40_000);
    r.strike(12.0, 1.0, 6_000);
    let v = r.take();
    assert_eq!(
        ons(&v).iter().map(|x| x.1).collect::<Vec<_>>(),
        vec![NOTES[2]]
    );
    assert_eq!(r.e.bell_stats().rebounds, 1);
    // A real second strike as strong as half the first plays...
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 3.0, 3_600);
    r.hold(pose(12.0), 40_000);
    r.strike(12.0, 1.8, 3_600);
    assert_eq!(
        ons(&r.take()).iter().map(|x| x.1).collect::<Vec<_>>(),
        vec![NOTES[2], NOTES[3]]
    );
    // ...and so does a soft one once the hard one is 250 ms old.
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 3.0, 3_600);
    r.hold(pose(0.0), 150_000);
    r.strike(0.0, 0.7, 3_600);
    assert_eq!(ons(&r.take()).len(), 2);
}

#[test]
fn one_note_at_a_time_across_fast_note_changes() {
    // Alternate notes every 150 ms with 600 ms notes: each new strike ends
    // the previous note first (monophonic), in the same sample.
    let mut r = Rig::new(bell_cfg());
    let rolls = [0.0, 14.0, -14.0, 28.0, 0.0, -28.0, 14.0, 0.0];
    for &roll in &rolls {
        r.hold(pose(roll), 40_000);
        r.strike(roll, 2.0, 3_600);
    }
    r.hold(pose(0.0), 700_000);
    let v = r.take();
    assert_eq!(ons(&v).len(), rolls.len());
    assert_monophonic(&v);
    assert_eq!(offs(&v).len(), rolls.len());
    for w in v.windows(2) {
        if let (MidiMessage::NoteOff { .. }, MidiMessage::NoteOn { .. }) = (w[0].1, w[1].1) {
            assert_eq!(w[0].0, w[1].0, "off and the next on go out together");
        }
    }
}

#[test]
fn minimum_interval_and_repeated_notes() {
    let mut r = Rig::new(bell_cfg());
    // Two impacts 40 ms apart (cooldown 80 ms): one note.
    r.step(Pose {
        hp: 2.0,
        ..pose(0.0)
    });
    r.hold(pose(0.0), 40_000);
    r.step(Pose {
        hp: 2.0,
        ..pose(0.0)
    });
    r.hold(pose(0.0), 200_000);
    assert_eq!(ons(&r.take()).len(), 1);
    // Same note struck again 150 ms apart: off then on, every time.
    for _ in 0..4 {
        r.strike(0.0, 2.0, 3_600);
        r.hold(pose(0.0), 50_000);
    }
    let v = r.take();
    assert_eq!(ons(&v).len(), 4);
    let mut sounding = false;
    for (_, m) in &v {
        match m {
            MidiMessage::NoteOn { .. } => {
                assert!(!sounding, "note on while sounding");
                sounding = true;
            }
            MidiMessage::NoteOff { .. } => sounding = false,
            _ => {}
        }
    }
    // 8 strikes per second (125 ms apart) all play.
    let mut r = Rig::new(bell_cfg());
    for _ in 0..8 {
        r.step(Pose {
            hp: 2.0,
            ..pose(0.0)
        });
        r.step(Pose {
            hp: 2.0,
            ..pose(0.0)
        });
        r.hold(pose(0.0), 125_000 - 2 * DT);
    }
    assert_eq!(ons(&r.take()).len(), 8);
}

#[test]
fn note_ends_after_its_length() {
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 2.0, 3_600);
    r.hold(pose(0.0), 600_000);
    let v = r.take();
    assert_eq!(ons(&v).len(), 1);
    assert_eq!(offs(&v), vec![64]);
}

#[test]
fn latch_plays_the_note_held_before_the_strike() {
    // Roll crosses into zone 3 12 ms before the impact: zone 2 still plays.
    let mut r = Rig::new(bell_cfg());
    r.hold(pose(16.0), 12_000);
    assert_eq!(r.e.bell_zone(), Some(3));
    r.strike(16.0, 2.0, 3_600);
    assert_eq!(ons(&r.take())[0].1, 64);
    assert_eq!(r.e.bell_stats().latched, 1);
    // Settled for 60 ms: the new note plays.
    let mut r = Rig::new(bell_cfg());
    r.hold(pose(16.0), 60_000);
    r.strike(16.0, 2.0, 3_600);
    assert_eq!(ons(&r.take())[0].1, 67);
}

#[test]
fn fast_roll_at_the_onset_is_a_selection_move() {
    let mut r = Rig::new(bell_cfg());
    r.step(Pose {
        roll_rate: 600.0,
        ..pose(0.0)
    });
    r.step(Pose {
        hp: 1.0,
        roll_rate: 600.0,
        ..pose(0.0)
    });
    r.hold(pose(0.0), 200_000);
    assert!(ons(&r.take()).is_empty());
    assert_eq!(r.e.bell_stats().guarded, 1);
    // A normal strike right after still plays.
    r.strike(0.0, 2.0, 3_600);
    assert_eq!(ons(&r.take()).len(), 1);
}

#[test]
fn face_down_mutes_and_back_up_plays() {
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 2.0, 3_600);
    r.take();
    // Turn face down while the note sounds: it ends at once.
    r.hold(pose(150.0), 20_000);
    assert!(r.e.bell_muted());
    assert_eq!(offs(&r.take()), vec![64]);
    r.strike(150.0, 3.0, 3_600);
    assert!(ons(&r.take()).is_empty());
    assert_eq!(r.e.bell_stats().muted, 1);
    // Between the mute levels it stays muted; back near level it plays.
    r.hold(pose(90.0), 50_000);
    assert!(r.e.bell_muted());
    r.hold(pose(0.0), 100_000);
    assert!(!r.e.bell_muted());
    r.strike(0.0, 2.0, 3_600);
    assert_eq!(ons(&r.take()).len(), 1);
}

#[test]
fn nothing_plays_before_the_gyro_settles() {
    let mut e = Engine::new(bell_cfg());
    e.connect(0);
    let mut t = 0u32;
    let mut notes = 0;
    for i in 0..600u32 {
        t += DT;
        let hp = if i % 100 == 50 { 2.0 } else { 0.0 };
        e.motion(t, sample(Pose { hp, ..pose(0.0) }));
        while let Some(m) = e.next_message(t) {
            if matches!(m, MidiMessage::NoteOn { .. }) {
                notes += 1;
            }
        }
    }
    assert_eq!(notes, 0);
}

#[test]
fn selection_moves_with_handling_noise_never_trigger() {
    // 60 s of rolling between notes (±30° at 0.7 Hz) with ±0.2 g of
    // handling noise on the strike signal and moderate roll rates.
    let mut r = Rig::new(bell_cfg());
    let mut n = Noise(7);
    let steps = 60_000_000 / DT;
    for i in 0..steps {
        let s = i as f32 * DT as f32 * 1e-6;
        let w = 2.0 * core::f32::consts::PI * 0.7;
        r.step(Pose {
            pitch: 5.0 * n.next(),
            roll: 30.0 * (w * s).sin(),
            hp: 0.2 * n.next(),
            roll_rate: 30.0 * w * (w * s).cos(),
        });
    }
    assert!(ons(&r.take()).is_empty());
    assert!(r.e.bell_stats().zone_changes > 100);
}

#[test]
fn works_across_the_clock_wrap() {
    let mut r = Rig::at(bell_cfg(), u32::MAX - 1_500_000);
    for _ in 0..6 {
        r.strike(0.0, 2.0, 3_600);
        r.hold(pose(0.0), 200_000);
    }
    r.hold(pose(0.0), 700_000);
    let v = r.take();
    assert_eq!(ons(&v).len(), 6);
    assert_eq!(offs(&v).len(), 6);
}

#[test]
fn bell_ignores_percussion_strikes_and_flicks() {
    let cfg = Config {
        percussion_enabled: true,
        strike_directions: 4,
        gesture_axis: Some(Axis::Z),
        ..bell_cfg()
    };
    let mut r = Rig::new(cfg);
    // A tap event from the shared detector and a big flick: no notes.
    for _ in 0..50 {
        r.t = r.t.wrapping_add(DT);
        r.e.motion(
            r.t,
            MotionSample {
                tap: Some(2.0),
                tap_dir: [1.0, 0.0, 0.0],
                gyro_dps: [0.0, 0.0, 1500.0],
                ..sample(pose(0.0))
            },
        );
        r.e.tick(r.t);
        while let Some(m) = r.e.next_message(r.t) {
            r.out.push((r.t, m));
        }
    }
    assert!(ons(&r.take()).is_empty());
}

#[test]
fn switching_away_from_bell_ends_its_note() {
    let mut r = Rig::new(bell_cfg());
    r.strike(0.0, 2.0, 3_600);
    r.take();
    r.e.set_config(Config {
        mode: Mode::TiltStrike,
        ..bell_cfg()
    });
    let mut v = Vec::new();
    while let Some(m) = r.e.next_message(r.t) {
        v.push((r.t, m));
    }
    assert_eq!(offs(&v), vec![64]);
    assert_eq!(r.e.bell_zone(), None);
}

// ---- regression: the other modes are unchanged ----

/// A scripted session exercising touch, tilt, taps, directional strikes and
/// flicks, with `hp` on every motion sample.
fn session(cfg: Config, hp: impl Fn(u32) -> f32) -> Vec<(u32, MidiMessage)> {
    let mut e = Engine::new(cfg);
    let mut out = Vec::new();
    let mut t = 1_000u32;
    e.connect(t);
    for i in 0..4_000u32 {
        t += DT;
        let s = i as f32 * DT as f32 * 1e-6;
        let tap = (i % 400 == 399).then_some(1.5);
        e.motion(
            t,
            MotionSample {
                calibrated: true,
                rotation_dps: 100.0 * (3.0 * s).sin().abs(),
                pitch_deg: 30.0 * (1.3 * s).sin(),
                roll_deg: 40.0 * (0.9 * s).sin(),
                gyro_dps: [50.0, 20.0, 600.0 * (5.0 * s).sin()],
                tap,
                tap_dir: [0.8, 0.1, 0.5],
                accel_hp_g: hp(i),
            },
        );
        if i % 8 == 0 {
            let touching = (i / 300) % 2 == 1;
            e.touch(
                t,
                touching.then_some(TouchSample {
                    location: (s * 0.3).fract(),
                    size: 0.3,
                }),
            );
        }
        e.tick(t);
        while let Some(m) = e.next_message(t) {
            out.push((t, m));
        }
    }
    out
}

#[test]
fn other_modes_ignore_the_new_strike_signal() {
    let base = Config {
        percussion_enabled: true,
        strike_directions: 4,
        gesture_axis: Some(Axis::Z),
        ..Config::default()
    };
    for mode in [
        Mode::Touch,
        Mode::TiltNotes,
        Mode::Theremin,
        Mode::TiltStrike,
    ] {
        for voicing in [false, true] {
            let cfg = Config {
                mode,
                strike_voicing: voicing,
                ..base
            };
            let quiet = session(cfg, |_| 0.0);
            let mut n = Noise(42);
            let noisy: Vec<f32> = (0..4_000).map(|_| 3.0 * n.next().abs()).collect();
            let loud = session(cfg, |i| noisy[i as usize]);
            assert!(!quiet.is_empty());
            assert_eq!(quiet, loud, "{mode:?} voicing={voicing}");
        }
    }
}

#[test]
fn defaults_are_unchanged() {
    let c = Config::default();
    assert_eq!(c.mode, Mode::Touch);
    assert!(!c.percussion_enabled);
    assert_eq!(c.tap_threshold_g, 0.8);
    assert_eq!(c.tap_cooldown_us, 120_000);
}
