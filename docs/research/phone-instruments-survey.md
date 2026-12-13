<!-- SPDX-FileCopyrightText: Copyright (c) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Motion and Touch Musical Instruments on Mobile Phones: A Survey of Paradigms, Algorithms, and Ensemble Systems

*Trillium research paper 1 · Ambient Lab · prepared Dec 12, 2026 · companion paper: [Playable Intelligence: AI in Motion-and-Touch Instruments](./playable-intelligence-ai.md)*

## Abstract

Since the smartphone arrived, it has been both a sensor package (multitouch, three-axis accelerometer, gyroscope, magnetometer, microphone, camera, GPS, haptic actuator) and a capable real-time synthesizer. This survey reviews twenty years of academic work (NIME, ICMC, Computer Music Journal, Organised Sound, CHI/TEI, IEEE Access) and commercial practice. It covers instruments that use motion and touch to make music on phones, deliberately setting aside on-screen piano clones. We propose a two-level taxonomy. The first level covers nine single-player interaction paradigms: tilt and rotation, impact and tap percussion, shaking, continuous or "bowed" touch, breath and microphone, isomorphic and constrained grids, intelligent or harmony-constrained instruments, generative and ambient canvases, and dataflow or graph-flow systems. The second level covers five multi-player topologies: conducted, chamber or peer-to-peer, role-split, shared-canvas, and emergent or crowd. For each paradigm we describe the sensing and gesture-detection pipeline, the mapping topology (1:1, 1:many, many:many, and layered), the synthesis or generative algorithm (physical, modal, granular, sample-based, rule-based, probabilistic), and the feedback loop. We then review the transport and synchronization layer (OSC, RTP-MIDI, BLE-MIDI, MPE, Ableton Link, WebSockets) and its latency constraints. Three findings recur. First, the most successful phone instruments constrain the musical output space, through scales, harmony rules, or generative processes, so that novices sound good immediately while gesture still matters. Second, physically meaningful metaphors (blowing, swinging, striking, tracing) are the strongest drivers of usability. Third, group play depends less on raw latency than on a shared clock and a shared musical constraint. We close by translating these findings into design requirements for Trillium Sense.

## 1. Introduction and scope

Mobile music research was first framed at NIME by Tanaka's PDA-based collaborative system [13] and by the Mobile Music Technology workshop series [14]. Early surveys of the phone as an instrument [11, 12] showed that phones had enough sensing and computing power to be expressive instruments. What was missing was generic synthesis software, mapping and authoring tools, and simple ad-hoc networking. The iPhone (2007) and its App Store (2008) removed most of those obstacles almost at once. Smule's Ocarina [8, 9] and Eno and Chilvers's Bloom [3] both appeared in 2008, and the Stanford Mobile Phone Orchestra (MoPhO) gave its first concert in January 2008 [10].

**Scope.** We include instruments whose primary control is the phone's own motion, touch, or microphone, plus closely related handheld controllers (Artiphon Orba [63]) and frameworks for building such instruments. We exclude conventional on-screen keyboards and DAWs unless they introduce a novel gesture or mapping.

**Method.** We built the corpus from the NIME proceedings archive, the ICMC proceedings (Michigan Publishing), CMJ (MIT Press), Organised Sound (Cambridge), ACM TEI/CHI, IEEE Access, developer documentation, and vendor pages. Every bibliography entry was located via web search and its link was fetched on Dec 12, 2026. Links that returned HTTP 403 or 429 to an automated client (publisher DOIs, ACM, Apple) were kept, because those codes indicate bot blocking rather than a dead page. Each of them was independently confirmed in search results. Any link that returned 404 was replaced or dropped. Claims about commercial products come from the vendor or App Store pages cited and are current only as of that date.

**Analytic lens.** For each instrument we describe four layers:
1. **Sensing and gesture detection:** raw signals to events or continuous controls.
2. **Mapping:** controls to musical parameters [42, 43, 19].
3. **Sound or music engine:** synthesis or generative algorithm.
4. **Feedback:** visual, haptic, social.

We evaluate along Wessel and Wright's "low entry fee with no ceiling on virtuosity" [41], Jordà's efficiency (musical output complexity relative to control input complexity, corrected for performer freedom) [44], and Fels et al.'s transparency of mapping for player and audience [43].

## 2. Background: the phone as a sensor-instrument

### 2.1 Sensors and fusion
Modern phones expose fused "device motion": attitude (quaternion or rotation matrix), rotation rate, gravity, and user acceleration with gravity removed. On iOS this is CMDeviceMotion in Core Motion [66]. Separating gravity from user acceleration is the single most useful preprocessing step for music:
- **Gravity** (a slowly varying vector) gives tilt, a stable continuous controller.
- **User acceleration** gives impulsive events: hits, shakes, swings.

Where raw IMU data is used (for example on an attached microcontroller such as Trillium's T0/T1), a complementary or gradient-descent quaternion filter such as Madgwick's [48] is the standard low-cost choice. It integrates gyroscope rate and applies a correction step from the normalized accelerometer and magnetometer, using one gain β in IMU mode. The phone and an external MCU can therefore share one orientation representation (a quaternion) and one mapping layer.

### 2.2 Gesture and onset detection
Three families recur in the literature:
1. **Threshold and peak picking on |a_user| or jerk.** This detects strikes, bumps, and shakes. Velocity is taken from peak magnitude, and a refractory period suppresses double triggers. ZooZBeat maps shake intensity to pitch and uses tilt to subdivide notes [21]. Tok! turns the phone itself into a drumstick that produces acoustic sound [28].
2. **Envelope following on continuous signals.** Examples are microphone RMS for breath (Ocarina [8]) and smoothed tilt angle for expression (ThumbJam [58]). Typical smoothing is a one-pole low-pass filter or attack/release envelope. Hysteresis is added where a continuous signal is quantized to discrete steps.
3. **Template and statistical gesture recognition.** The IRCAM Gesture Follower uses a left-to-right HMM with one state per template sample. It continuously estimates both which gesture is being performed and how far through it the performer is [47], which enables "following" rather than only post-hoc classification. The Wekinator lets musicians train regressors and classifiers interactively from demonstration [46]. This interactive machine-learning approach to mapping is a bridge to the companion AI paper.

### 2.3 Mapping theory
Hunt, Wanderley, and Paradis showed that the mapping layer, not the sensor or the synthesizer, largely defines an instrument's character and learnability. They also showed that many-to-many ("convergent and divergent") mappings are more engaging than 1:1 mappings, though harder to learn at first [42]. Fels, Gadd, and Mulder argue that metaphor makes mappings transparent to both player and audience [43]. Tanaka proposed three layers for mobile instruments: binary activation, basic parameter control, and expressive modulation [19]. Essl's SpeedDial [18] and urMus [17] make mapping itself a live, editable dataflow graph (source to manipulator to sink). That idea reappears commercially in TC-11's programmable patch system [57] and in Reactable Mobile's modular tables [64].

### 2.4 Latency and audio engines
Wessel and Wright set the oft-cited target of low and, above all, stable latency for intimate control [41]. On phones, the gap between touch or motion and sound is dominated by:
- the sensor sampling rate,
- the UI event path,
- the audio buffer size.

Embedding a DSP language in the app keeps the loop local and short. Examples are ChucK in Ocarina [8], MoMu [16], libpd [23] and MobMuPlat [24], and Faust (used by moForte [59]).

## 3. Single-player paradigms: a taxonomy

Table 1 summarises the nine paradigms. The subsections give the algorithmic detail and representative systems.

| # | Paradigm | Primary sensing | Typical mapping | Engine / algorithm | Representative systems |
|---|---|---|---|---|---|
| P1 | Tilt and rotation as continuous control | Gravity vector, attitude | 1:1 or 1:many to pitch bend, volume, filter, pan | Any; often sample or physical model | ThumbJam [58], Ocarina vibrato [8], TC-11 [57], Orba tilt and spin [63] |
| P2 | Impact and tap percussion ("drum-like") | User-acceleration peaks, touch-down velocity | Event with velocity; refractory gating | Samples, modal or acoustic object | Tok! [28], ZooZBeat [21], Orba bump [63] |
| P3 | Shake and swing | Acceleration energy, periodicity | Energy to density, pitch, or tremolo; swing to Doppler | Granular, samples; acoustic Doppler | ZooZBeat [21], Pocket Gamelan [20], ThumbJam shake [58] |
| P4 | Continuous or "bowed" touch | Touch x/y, velocity, area, multitouch traces | Position to pitch, timbre, playhead; MPE per-voice | Physical models, granular, waveform scrubbing | GeoShred [59], Samplr [60], Borderlands [22], TC-11 [57] |
| P5 | Breath and microphone | Mic RMS envelope, onset, pitch | Envelope to amplitude; mic as audio source | Envelope follower; wind models | Ocarina [8], MoPhO "Wind Chimes" [15] |
| P6 | Isomorphic and constrained grids | Touch on a scale-locked lattice | Scale or mode quantized; no "wrong notes" | Samples, physical model | GeoShred isomorphic surface [59], ThumbJam scales [58], echobo [27], Ableton Note [62] |
| P7 | Intelligent and harmony-constrained instruments | Pointer or touch x/y | 1:many through harmony rules | Rule-based voice generation | Music Mouse [1, 2], echobo master/audience chords [27] |
| P8 | Generative and ambient canvases | Taps, traces, object placement | Gesture seeds a process; 1:many over time | Probabilistic or rule-based generation, delay loops | Bloom [3], Trope [4], Scape [5], Reflection [6] |
| P9 | Dataflow and graph-flow systems | Any sensor routed through a patch graph | Many:many; user-editable | Modular synthesis, Pd, Lua, scripted UIs | Reactable Mobile [64], urMus [17], SpeedDial [18], MobMuPlat [24], Control [25], TC-11 [57] |

### 3.1 P1 – Tilt and rotation
**Nature.** Tilt is the phone's most reliable continuous controller. It is absolute, self-centring (gravity always provides a reference), and visible to an audience.

**Algorithm.**
1. Project the gravity vector onto the device axes to get pitch and roll angles.
2. Dead-zone around rest.
3. Apply a nonlinear (often exponential) curve.
4. Smooth with a one-pole low-pass filter.
5. Map to a controller (CC, pitch bend, or MPE dimension).

ThumbJam documents vertical tilt controlling volume or pitch bend, horizontal tilt controlling pan or pitch bend, and shake controlling vibrato and tremolo, with loudest volume at about 45° toward the player [58]. Ocarina uses accelerometer tilt for vibrato depth and rate [8, 9]. Orba's "tilt" and "spin" gestures play the role of a mod wheel and a knob [63].

**Design lesson.** Tilt works best as *modulation layered on discrete note events* (Tanaka's third layer [19]), not as the note source itself.

### 3.2 P2 – Impact and tap percussion
**Nature.** The drum metaphor is universally legible and fits phones well, because the IMU sees strikes as sharp acceleration transients.

**Algorithm.**
1. High-pass filter user acceleration, or take its jerk.
2. Detect peaks above an adaptive threshold.
3. Map peak magnitude to MIDI velocity, with a refractory window of roughly 30–80 ms to suppress double triggers. (This window is a common engineering choice, not a standard.)
4. Optionally classify direction (which face struck) to choose the instrument voice.

Tok! takes this to the acoustic extreme. Co-located phones become drumsticks played on real surfaces, following a synchronized shared score with collaborative scoring [28]. For touch-screen percussion, contact area and touch-down velocity stand in for force. Core Haptics can return a transient "click" so the glass feels struck [67].

**Lesson for a handpan.** Tap location chooses the tone field, and tap velocity (or contact area plus device acceleration at impact) gives dynamics.

### 3.3 P3 – Shake and swing
**Nature.** Shaking is energetic and rhythmic. Swinging uses the phone as a moving sound source.

**Algorithm.** Measure windowed RMS energy and dominant periodicity (autocorrelation or zero-crossing rate of an acceleration axis). Map energy to density, pitch, or tremolo, and periodicity to tempo. ZooZBeat maps shake intensity to pitch and tilt to rhythmic subdivision, and it quantizes the results into loops [21]. Pocket Gamelan swung phones in pouches on cords over players' heads, producing real Doppler shift and chorusing, with Bluetooth messages retuning the ensemble [20].

**Lesson.** Shake gestures are fun but tiring. They suit short, accent-like control and party or toy modes better than sustained melody.

### 3.4 P4 – Continuous or "bowed" touch
**Nature.** Touch trajectories, rather than taps, give continuous pitch, timbre, and time control, the mobile analogue of bowing or sliding.

**Algorithms.**
- **Physical modelling.** GeoShred pairs Jordan Rudess's multitouch performance surface with a physically modelled guitar. moForte describes the model as a hybrid of extended Karplus–Strong, digital waveguide, and commuted synthesis, with string physics, fret collisions, and body models [59]. Its lineage runs back to Karplus–Strong [49] and Smith's waveguides [50]. Per-finger pitch glide maps naturally to MPE (per-note channel pitch bend, channel pressure, and CC74) [40].
- **Waveform scrubbing and granular synthesis.** Samplr lets players touch audio waveforms directly, with six sample slots, eight play modes, and a gesture recorder for sequencing [60]. Borderlands represents audio as movable "sound quads" and lets users place "grain clouds" that sample them, a visual mapping of granular synthesis parameters (position, density, duration, pitch) [22].
- **Gesture-only synthesis.** TC-11 deliberately has no on-screen knobs or sliders. Every parameter is driven by multitouch gestures and device motion through a programmable patch [57].

**Lesson.** Continuous touch gives the highest expressive ceiling of any phone paradigm, but it needs strong visual feedback (trails, waveforms) for players to learn it.

### 3.5 P5 – Breath and microphone
**Nature.** Breath into the microphone is perhaps the most celebrated phone metaphor.

**Algorithm.** Ocarina tracks breath amplitude with an envelope follower (written in ChucK) to drive intensity. Four multitouch "holes" give 16 fingerings, and tilt adds vibrato. It is pitch-precise and key- or mode-mappable, so beginners rarely play out of tune [8, 9]. Its "World Listener" streamed other players' recorded gestures with their locations, an early asynchronous social layer [8, 9]. MoPhO likewise used the microphone in pieces such as "Wind Chimes" [15].

**Caveat.** Wind noise and feedback with the loudspeaker are the practical failure modes, so gate and high-pass the mic envelope.

### 3.6 P6 – Isomorphic and constrained grids
**Nature.** An isomorphic layout (every interval has the same shape anywhere on the grid) plus scale-locking turns a flat glass surface into a forgiving instrument.

**Algorithm.** Quantize x/y to a lattice whose rows are offset by a fixed interval (for example a fourth). Optionally snap to a scale or mode mask, with continuous glide inside a cell [59, 58]. echobo constrains audience keys to the current chord chosen by a master musician [27]. Ableton Note offers scale-aware pads for sketching on iPhone [62].

**Lesson.** Constraint is the most powerful usability lever. "No wrong notes" lets a novice make music immediately, and the expert can widen the scale mask.

### 3.7 P7 – Intelligent and harmony-constrained instruments: Music Mouse
**Nature.** Laurie Spiegel's *Music Mouse – An Intelligent Instrument* (1986; Macintosh, later Amiga and Atari ST) turns mouse x/y movement into four musical voices. The computer keyboard selects scales, harmonic modes, voicing, transposition, tempo, and MIDI parameters, and the program's built-in harmony rules handle much of the voice-leading [1]. In 2026 Eventide released a modern macOS and Windows edition in collaboration with Spiegel, adding MIDI and DAW sync [2].

**Algorithm (as documented in the manual [1]).**
- Mouse x and y each drive voices through the current scale and harmony table.
- The q–y keys select the harmony type: equal-tempered/chromatic, octatonic, Middle Eastern (non-microtonal approximation), diatonic/tonal (the default), pentatonic/modal, or cycle-of-fourths/quartal.
- Switches set parallel or contrary motion, both for the mouse voices and for the added patterns.
- Voicing formats (for example the default Chord-Melody) and an "added patterning" key generate rhythmic figures across the four voices.

This is a **1:many mapping through a rule system**: a two-degree-of-freedom gesture yields coherent four-voice harmony.

**Why it matters for phones.** Music Mouse is the archetype of what this survey calls *intelligent instruments*. The performer steers and the instrument supplies musical knowledge. A phone's tilt (two degrees of freedom) or a touch point maps directly onto the Music Mouse model. It is a strong template for a "basic motion instrument" that still sounds musical.

### 3.8 P8 – Generative and ambient canvases: Eno and Chilvers
**Nature.** Brian Eno described generative music in 1996 as rule-based, probabilistic systems whose output is unpredictable, unrepeatable, and never finished [7]. The idea came to phones through four Eno–Chilvers apps.

- **Bloom (2008).** A tap creates an expanding circle and a note, with vertical position setting pitch. Played notes repeat in a loop that slowly fades, with adjustable delay. If left idle, Bloom generates its own patterns, and selectable "moods" alter scale and timbre [3]. Wired's review describes the tap-to-bloom interaction [3b].
- **Trope (2009).** The player traces shapes rather than tapping, steering darker, evolving soundscapes [4].
- **Scape (2012).** The player arranges visual elements and backgrounds that react to one another, so the music never plays the same way twice [5].
- **Reflection (2017).** A passive generative edition of Eno's album. It uses rules, probabilities, and randomisation over pitch, timing, velocity, and density, and its harmony shifts with the time of day [6].

**Algorithm family.**
- Event loops with per-note decay (a delay line in the symbolic domain).
- Constrained random walks over a scale.
- Probabilistic rule sets in which objects or "elements" carry behaviours and interact (Scape).
- Slow global modulation (Reflection's time-of-day harmony).

The gesture *seeds and steers* a process (1:many over time) rather than triggering each note.

**Lesson.** Generative canvases give the best "toy" experience: instant beauty, zero skill floor, and a calm visual language. They are the natural home for Trillium's "complex generative systems using inputs to impact graph flow."

### 3.9 P9 – Dataflow and graph-flow systems
**Nature.** The instrument is a user-editable graph of sensors, processors, and sound generators.
- **Reactable Mobile** brings the reacTable's tangible modular model [45] to iOS. Players build tables from oscillators, loop players, samplers, filters, sequencers, LFOs, mic input, and accelerometer controls [64]. Its last update was in 2016, and the vendor page describes the product as legacy, which shows the maintenance risk of commercial apps.
- **urMus** (Lua plus dataflow) [17], **SpeedDial** (live remapping on a Nokia N95) [18], **MoMu** [16], **libpd** [23], **MobMuPlat** (Pd patches with custom mobile GUIs, sensors, MIDI/HID, and network ensembles) [24], and **Control** (JSON- and HTML-defined interfaces sending OSC or MIDI) [25] are the research and open-source lineage.

**Lesson.** Graph systems have the highest ceiling and the highest entry fee. Commercial success came when the graph was hidden behind presets (TC-11 patches, Reactable demo tables), with the graph exposed only to advanced users.

### 3.10 Synthesis engines relevant to a handpan
A handpan (the Hang was created in 2000 in Bern by PANArt's Felix Rohner and Sabina Schärer [53]) is acoustically a set of tuned note fields on a steel shell. Morrison and Rossing measured each note field's principal modes, the fundamental, octave, and a higher compound-fifth mode, tuned close to a 1:2:3 relation, and documented coupling between note fields [52]. That makes it an ideal target for **modal synthesis** [51]:
- each tone field is a bank of three to six exponentially decaying resonators (a sum of damped sinusoids, or biquad resonators excited by a short noise or impulse burst whose brightness tracks strike velocity);
- light cross-coupling between fields adds the characteristic shimmer.

Modal banks are cheap enough to run polyphonically on any phone.

### 3.11 Visual and haptic feedback loops
Across successful apps, visual feedback is causal, immediate, and minimal:
- Bloom's ripples [3]
- Ocarina's glowing holes [8]
- Borderlands' grain clouds [22]
- Samplr's playheads [60]

Haptics remain underused in the literature. Core Haptics can play transient and continuous patterns with controllable intensity and sharpness [67], so a struck tone field can "click" back and a sustained drone can purr. Turchet's smart-instrument principles likewise argue for sensor and actuator closure and embedded intelligence [54].

## 4. Multi-player and ensemble paradigms

### 4.1 Taxonomy
Weinberg's theory of interconnected musical networks classifies systems by goal (process- versus structure-centred), social organisation (centralised or decentralised; monarchic or democratic), and network topology [35]. Turchet et al.'s Internet of Musical Things extends this to musician–musician, audience–musician, and audience–audience interaction [55]. Synthesising these with the mobile literature, we identify five topologies.

| Topology | Control structure | Shared constraint | Representative systems |
|---|---|---|---|
| T1 Conducted | One conductor or master steers many players | Chord, tempo, or section set centrally | echobo (master chords constrain audience) [27]; massMobile (performer-configured participatory UIs) [26] |
| T2 Chamber / peer-to-peer | Small group of equal performers, each with an instrument | Shared tempo or score | MoPhO [10, 15]; Michigan Mobile Phone Ensemble [69]; Tok! [28]; Pocket Gamelan [20] |
| T3 Role-split | Different players own different musical functions (rhythm, harmony, texture) | Shared clock and key | ZooZBeat group modes [21]; MobMuPlat ensembles [24]; Hödl et al. audience control of selected parameters [31] |
| T4 Shared canvas | Many players act on one shared sonic or visual space | The canvas itself (one synthesis engine) | SWARMED [29]; Plink [65]; TweetDreams [30]; Soundworks / Collective Sound Checks [32, 33] |
| T5 Emergent / crowd / swarm | Large anonymous crowds; behaviour emerges from local rules | Server-side aggregation and rules | massMobile [26]; Rhizome [34]; TweetDreams [30] |

### 4.2 Representative systems
- **Mobile Phone Orchestras.** MoPhO started on Nokia N95s in 2008 [10]. It moved to iPhones with wearable glove speakers and the MoMu toolkit, with pieces built on multitouch (Colors), accelerometer (interV), and microphone (Wind Chimes) [15, 16]. Michigan's ensemble taught students to program phones as instruments [69].
- **Audience participation.**
  - *massMobile:* a client–server framework with web clients and a Max/MSP API [26].
  - *SWARMED:* a local Wi-Fi captive portal routes each browser to a compatible interface [29].
  - *TweetDreams:* tweets become melodies; an audience survey found about half could not take part for lack of a device or account [30].
  - *Hödl et al.:* smartphone participation in a band performance [31].
- **Web-native chamber play.** Soundworks gives co-located browsers a Node.js and socket.io architecture for touch- and motion-driven sound [32], used in IRCAM's Collective Sound Checks [33]. Rhizome bridges OSC, web pages, and MIDI with an OSC-like publish/subscribe protocol [34]. Plink lets strangers play together in a browser [65].
- **Acoustic co-presence.** Tok! co-located 2–4 phones as acoustic drumsticks on a synchronized score [28]. Pocket Gamelan used the physical motion of swung phones [20].

### 4.3 Transport and synchronization
| Layer | Role | Key properties |
|---|---|---|
| OSC [39] | Rich, typed messages over UDP or TCP | Flexible address space; no built-in clock sync; the research standard |
| RTP-MIDI / Apple Network MIDI [37, 68] | MIDI 1.0 over IP with a recovery journal for packet loss | Native on macOS and iOS through MIDINetworkSession; good for Ethernet or Wi-Fi to a DAW or Trillium Base |
| BLE-MIDI [38] | MIDI over a Bluetooth LE GATT service | Per-message 13-bit millisecond timestamps; connection interval adds jitter; ideal for phone ↔ MCU (Trillium T0) |
| MPE [40] | Per-note expression on a dedicated channel | Pitch bend, channel pressure, and CC74 per note; natural for continuous-touch and tilt-per-voice |
| Ableton Link [36] | Peer-to-peer shared beat, tempo, and phase timeline | No master; peers converge; any peer may change tempo; ideal for a T2 or T3 jam on one LAN |
| WebSocket / server [32, 34, 26] | Browser-based crowd participation | Zero-install; server aggregates; latency tolerable for T4 and T5 |

**Latency and clock design rule.** For T1, T4, and T5 the musical constraint (a chord, a canvas, or quantization to a shared grid) hides network jitter of tens to hundreds of milliseconds. For T2 and T3, a shared *clock* (Link's timeline [36]) matters more than raw network latency. Events are scheduled to the next beat subdivision on every device, and each device produces its own sound locally. Only RTP-MIDI and BLE-MIDI streaming to a single sound engine require tight jitter control. BLE timestamps [38] and the RTP-MIDI recovery journal [37] are the mitigations.

## 5. Cross-cutting findings

1. **Constraint creates usability.** Scale-locking (P6), harmony rules (P7), generative processes (P8), and master-controlled chords (T1) let novices make good-sounding music at once. This is the main reason Ocarina, Bloom, and echobo were successful [8, 3, 27].
2. **Metaphor beats menus.** Blowing, striking, swinging, and tracing are legible to player and audience alike [43]. The weakest apps expose parameter lists.
3. **Layered mapping is the sweet spot.** Discrete note events from touch or impact, expressive modulation from tilt and pressure, and slow structural change from generative processes match Tanaka's three layers [19] and Hunt et al.'s finding that many-to-many mappings increase engagement [42].
4. **Feedback must be causal and multisensory.** Immediate ripples or trails plus haptic transients close the loop on glass that has no tactile structure.
5. **Groups need a shared clock and a shared constraint, not just a network.** Link-style shared timelines and conductor or canvas constraints matter more than raw latency [36, 35].
6. **Longevity risk.** Several landmark apps are discontinued or legacy (Reactable Mobile [64]), and research systems often stop at the paper stage. Sustainable instruments need open formats (MIDI, OSC) and maintained engines.
7. **Gaps that remain:** rich haptics, sensor-fusion gestures beyond tilt, teachable (machine-learned) mappings [46, 47] in consumer apps, and small-group co-located play that needs no setup.

## 6. Implications for Trillium Sense

Trillium Sense treats the iPhone as a sensor (IMU plus microphone) with a touchpad, and it shares one mapping and MIDI layer with Trillium devices over USB, BLE, and Ethernet.

| Trillium goal | Survey evidence | Design requirement |
|---|---|---|
| Simple, attractive first experience | Bloom, Ocarina, echobo success through constraint [3, 8, 27] | First instrument plays in key at once; no setup screens before first sound |
| First instrument: Hang Pan, clean look, selectable scales | Morrison and Rossing modes [52]; modal synthesis [51]; constrained layouts (P6) | Modal-resonator engine, three to six modes per field tuned near 1:2:3 with slight coupling; scale presets (D Kurd, Celtic, Integral, Pygmy, and others) chosen as data; tap position selects field; tap velocity and impact acceleration give dynamics; tilt adds subtle shimmer or reverb; haptic transient on each strike |
| Basic motion to MIDI mapper | P1–P3 algorithms; Tanaka layers [19]; Music Mouse model [1] | Gravity-based tilt to CC or MPE with dead-zone, curve, and smoothing; impact detector (peak, velocity, refractory window); shake energy to density; optional harmony-constrained "Mouse mode" for musical output from two degrees of freedom |
| Generative graph-flow instruments | Eno–Chilvers [3–6]; graph systems [17, 24, 64] | A small node-graph model (sources, rules or probabilistic nodes, voices) hidden behind named presets; gestures seed and steer the process, never AI-written text in the UI |
| Internal sound by default; MIDI over USB, BLE, Ethernet | Local engines keep latency low [41]; transports in §4.3 | In-app audio engine by default; BLE-MIDI to the T0; RTP-MIDI to Trillium Base or a DAW; MPE option for continuous touch |
| Groups of people | T1–T5 taxonomy; Link [36] | Future "Jam" mode: Link-style shared tempo, a shared key or chord constraint chosen by one "conductor" phone, each phone sounding locally |
| Visual and haptic feedback | §3.11; Core Haptics [67] | Full-screen instrument with causal ripples and trails; the three-lobed Trillium oscilloscope motif as the visual language |

**Novelty opportunity.** No surveyed commercial product combines all four of:
1. a beautiful constrained acoustic instrument (handpan),
2. a transparent sensor-to-MIDI mapper that is identical on phone and external MCU hardware,
3. generative graph instruments, and
4. clock-synced group play.

Trillium's shared mapping layer across the iPhone and T0/T1/T2 hardware is the differentiator.

## 7. Limitations
- Self-review completed Dec 12, 2026: claims were checked against cited sources, unverifiable details (a publisher name, a co-author list, a vendor partnership) were removed, and the Music Mouse description was re-checked against the original manual.
- Vendor feature claims change with app updates; the claims here reflect vendor pages as of Dec 12, 2026.
- We did not run user studies or latency measurements; numeric guidance such as refractory windows is engineering practice, not cited measurement.
- Coverage of Android-only apps and of non-English literature is thin.
- Search is not exhaustive. NIME alone has thousands of papers, and this survey prioritises seminal and representative work.

## 8. Conclusion
Phone instruments succeed when they turn a small number of legible gestures into constrained, beautiful musical output, give immediate multisensory feedback, and, for groups, share a clock and a musical constraint. The literature from Music Mouse to Bloom, Ocarina, MoPhO, and echobo points consistently to *intelligent constraint* as the bridge between toy and instrument. That is exactly the space Trillium Sense is designed to occupy. The companion paper, [Playable Intelligence](./playable-intelligence-ai.md), examines where machine learning and AI agents can extend these paradigms: teachable mappings, generative partners, and multi-human/AI ensembles.

## Bibliography (verified Dec 12, 2026)

1. Spiegel, L. (1986). *Music Mouse – An Intelligent Instrument* [software and manual; Macintosh, later Amiga and Atari ST]. Manual mirror: https://www.exxosforum.co.uk/atari/mirror/tamw/Atari_Music_Mouse_Manual.pdf · Archived programs page: https://web.archive.org/web/20000412074752/http://retiary.org/ls/programs.html
2. Eventide Audio (2026). *Music Mouse by Eventide* (in collaboration with Laurie Spiegel) [software, macOS and Windows]. https://www.eventideaudio.com/software/music-mouse/ · Press release: https://www.eventideaudio.com/press-releases/eventide-audio-introduces-music-mouse-in-collaboration-with-laurie-spiegel/
3. Eno, B., & Chilvers, P. (2008). *Bloom* [iOS app]. https://apps.apple.com/us/app/bloom/id292792586 · 3b. Wired review (Oct 2008): https://www.wired.com/2008/10/review-brian-en/
4. Eno, B., & Chilvers, P. (2009). *Trope* [iOS app]. https://www.generativemusic.com/trope.html
5. Eno, B., & Chilvers, P. (2012). *Scape* [iPad app]. http://www.peterchilvers.com/?p=82
6. Eno, B., & Chilvers, P. (2017). *Brian Eno: Reflection* [app]. http://www.peterchilvers.com/?p=137
7. Eno, B. (1996). Generative Music. Talk at the Imagination Conference, San Francisco, June 8, 1996. *In Motion Magazine*. https://www.inmotionmagazine.com/eno1.html
8. Wang, G. (2009). Designing Smule's Ocarina: The iPhone's Magic Flute. *Proc. NIME 2009*, Pittsburgh. https://nime.org/proceedings/2009/nime2009_303.pdf
9. Wang, G. (2014). Ocarina: Designing the iPhone's Magic Flute. *Computer Music Journal*, 38(2), 8–21. https://ccrma.stanford.edu/~ge/publish/files/2014-cmj-ocarina.pdf
10. Wang, G., Essl, G., & Penttinen, H. (2008). Do Mobile Phones Dream of Electric Orchestras? *Proc. ICMC 2008*, Belfast, 331–338. https://mopho.stanford.edu/publish/mopho_icmc2008.pdf
11. Essl, G., Wang, G., & Rohs, M. (2008). Developments and Challenges Turning Mobile Phones into Generic Music Performance Platforms. *Proc. Mobile Music Workshop 2008*, Vienna. https://bpb-us-w2.wpmucdn.com/sites.uwm.edu/dist/0/236/files/2016/09/MMW08-generic-2509ix2.pdf
12. Essl, G., & Rohs, M. (2009). Interactivity for Mobile Music-Making. *Organised Sound*, 14(2), 197–207. https://doi.org/10.1017/S1355771809000302
13. Tanaka, A. (2004). Mobile Music Making. *Proc. NIME 2004*, Hamamatsu, 154–156. https://nime.org/proceedings/2004/nime2004_154.pdf
14. Gaye, L., Holmquist, L. E., Behrendt, F., & Tanaka, A. (2006). Mobile Music Technology: Report on an Emerging Community. *Proc. NIME 2006*, Paris, 22–25. https://nime.org/proceedings/2006/nime2006_022.pdf
15. Oh, J., Herrera, J., Bryan, N. J., Dahl, L., & Wang, G. (2010). Evolving the Mobile Phone Orchestra. *Proc. NIME 2010*, Sydney. https://nime.org/proc/nime2010_oh/
16. Bryan, N. J., Herrera, J., Oh, J., & Wang, G. (2010). MoMu: A Mobile Music Toolkit. *Proc. NIME 2010*, Sydney. https://momu.stanford.edu/toolkit/momu_nime2010.pdf
17. Essl, G., & Müller, A. (2010). Designing Mobile Musical Instruments and Environments with urMus. *Proc. NIME 2010*, Sydney, 76–81. https://nime.org/proceedings/2010/nime2010_076.pdf
18. Essl, G. (2009). SpeedDial: Rapid and On-The-Fly Mapping of Mobile Phone Instruments. *Proc. NIME 2009*, Pittsburgh. https://nime.org/proc/nime2009_essl/
19. Tanaka, A. (2010). Mapping Out Instruments, Affordances, and Mobiles. *Proc. NIME 2010*, Sydney, 88–93. https://nime.org/proceedings/2010/nime2010_088.pdf
20. Schiemer, G., & Havryliv, M. (2006). Pocket Gamelan: Tuneable Trajectories for Flying Sources in Mandala 3 and Mandala 4. *Proc. NIME 2006*, Paris. https://nime.org/proceedings/2006/nime2006_037.pdf
21. Weinberg, G., Beck, A., & Godfrey, M. (2009). ZooZBeat: A Gesture-Based Mobile Music Studio. *Proc. NIME 2009*, Pittsburgh. https://nime.org/proceedings/2009/nime2009_312.pdf
22. Carlson, C., & Wang, G. (2012). Borderlands: An Audiovisual Interface for Granular Synthesis. *Proc. NIME 2012*, Ann Arbor. https://nime.org/proceedings/2012/nime2012_152.pdf
23. Brinkmann, P., et al. (2011). Embedding Pure Data with libpd. *Proc. Pure Data Convention 2011*, Weimar. https://www.uni-weimar.de/kunst-und-gestaltung/wiki/images/Embedding_Pure_Data_with_libpd.pdf
24. Iglesia, D. (2016). The Mobility is the Message: The Development and Uses of MobMuPlat. *Proc. 5th International Pure Data Convention (PdCon16)*, New York. https://www.danieliglesia.com/mobmuplat/IglesiaMobMuPlatPaper.pdf · Software: https://danieliglesia.com/mobmuplat/
25. Roberts, C. (2011). Control: Software for End-User Interface Programming and Interactive Performance. *Proc. ICMC 2011*, Huddersfield, 425–428. http://www.charlie-roberts.com/pubs/Control_charles_roberts_icmc_2011.pdf
26. Weitzner, N., Freeman, J., Garrett, S., & Chen, Y.-L. (2012). massMobile – an Audience Participation Framework. *Proc. NIME 2012*, Ann Arbor. https://nime.org/proceedings/2012/nime2012_128.pdf
27. Lee, S. W., & Freeman, J. (2013). echobo: Audience Participation Using the Mobile Music Instrument. *Proc. NIME 2013*, Daejeon. https://nime.org/proceedings/2013/nime2013_291.pdf
28. Lee, S. W., Srinivasamurthy, A., Tronel, G., Shen, W., & Freeman, J. (2012). Tok!: A Collaborative Acoustic Instrument Using Mobile Phones. *Proc. NIME 2012*, Ann Arbor. https://nime.org/proc/nime2012_lee_c/
29. Hindle, A. (2013). SWARMED: Captive Portals, Mobile Devices, and Audience Participation in Multi-User Music Performance. *Proc. NIME 2013*, Daejeon. https://nime.org/proc/nime2013_hindle/
30. Dahl, L., Herrera, J., & Wilkerson, C. (2011). TweetDreams: Making Music with the Audience and the World Using Real-Time Twitter Data. *Proc. NIME 2011*, Oslo. https://nime.org/proc/nime2011_dahl/
31. Hödl, O., Kayali, F., & Fitzpatrick, G. (2012). Designing Interactive Audience Participation Using Smart Phones in a Musical Performance. *Proc. ICMC 2012*, Ljubljana, 236–242. https://hdl.handle.net/2027/spo.bbp2372.2012.042
32. Robaszkiewicz, S., & Schnell, N. (2015). Soundworks – A Playground for Artists and Developers to Create Collaborative Mobile Web Performances. *Proc. Web Audio Conference (WAC) 2015*, Paris. https://hal.science/hal-01580797
33. Schnell, N., Robaszkiewicz, S., Bevilacqua, F., & Schwarz, D. (2015). Collective Sound Checks: Exploring Intertwined Sonic and Social Affordances of Mobile Web Applications. *Proc. ACM TEI 2015*. https://doi.org/10.1145/2677199.2688808
34. Piquemal, S. *Rhizome: Web server for participative art performances and installations* [open-source software]. https://github.com/sebpiq/rhizome
35. Weinberg, G. (2005). Interconnected Musical Networks: Toward a Theoretical Framework. *Computer Music Journal*, 29(2), 23–39. https://opera.media.mit.edu/publications/weinberg_cmj2005_interconnected_musical_networks.pdf
36. Goltz, F. (2018). Ableton Link – A Technology to Synchronize Music Software. *Proc. Linux Audio Conference 2018*, Berlin. https://lac.linuxaudio.org/2018/pdf/42-paper.pdf · Documentation: https://ableton.github.io/link/
37. Lazzaro, J., & Wawrzynek, J. (2011). *RTP Payload Format for MIDI* (RFC 6295). IETF. https://www.rfc-editor.org/info/rfc6295
38. MIDI Manufacturers Association & AMEI (2015). *Specification for MIDI over Bluetooth Low Energy (BLE-MIDI) 1.0*. https://midi.org/midi-over-bluetooth-low-energy-ble-midi
39. Wright, M., & Freed, A. (1997). Open SoundControl: A New Protocol for Communicating with Sound Synthesizers. *Proc. ICMC 1997*, Thessaloniki, 101–104. https://opensoundcontrol.stanford.edu/files/1997-ICMC-OSC.pdf
40. MIDI Manufacturers Association (2018). *MIDI Polyphonic Expression (MPE) Specification*, RP-053 v1.0. https://midi.org/mpe-midi-polyphonic-expression
41. Wessel, D., & Wright, M. (2002). Problems and Prospects for Intimate Musical Control of Computers. *Computer Music Journal*, 26(3), 11–22. https://cnmat.berkeley.edu/sites/default/files/2002_problems-and-prospects-for-intimate-musical-control-of-computers.pdf
42. Hunt, A., Wanderley, M. M., & Paradis, M. (2003). The Importance of Parameter Mapping in Electronic Instrument Design. *Journal of New Music Research*, 32(4), 429–440 (earlier version in *Proc. NIME 2002*). https://doi.org/10.1076/jnmr.32.4.429.18853
43. Fels, S., Gadd, A., & Mulder, A. (2002). Mapping Transparency Through Metaphor: Towards More Expressive Musical Instruments. *Organised Sound*, 7(2), 109–126. https://doi.org/10.1017/S1355771802002042
44. Jordà, S. (2004). Digital Instruments and Players: Part I – Efficiency and Apprenticeship. *Proc. NIME 2004*, Hamamatsu. https://nime.org/proceedings/2004/nime2004_059.pdf
45. Jordà, S., Geiger, G., Alonso, M., & Kaltenbrunner, M. (2007). The reacTable: Exploring the Synergy Between Live Music Performance and Tabletop Tangible Interfaces. *Proc. ACM TEI 2007*, Baton Rouge, 139–146. https://doi.org/10.1145/1226969.1226998
46. Fiebrink, R., Trueman, D., & Cook, P. R. (2009). A Meta-Instrument for Interactive, On-the-Fly Machine Learning. *Proc. NIME 2009*, Pittsburgh. https://nime.org/proceedings/2009/nime2009_280.pdf
47. Bevilacqua, F., et al. (2010). Continuous Realtime Gesture Following and Recognition. In *Gesture in Embodied Communication and Human-Computer Interaction (GW 2009)*, LNCS 5934, Springer. https://link.springer.com/chapter/10.1007/978-3-642-12553-9_7
48. Madgwick, S. O. H. (2010). *An Efficient Orientation Filter for Inertial and Inertial/Magnetic Sensor Arrays* (internal report). https://x-io.co.uk/downloads/madgwick_internal_report.pdf
49. Karplus, K., & Strong, A. (1983). Digital Synthesis of Plucked-String and Drum Timbres. *Computer Music Journal*, 7(2). https://doi.org/10.2307/3680062
50. Smith, J. O. III (1992). Physical Modeling Using Digital Waveguides. *Computer Music Journal*, 16(4), 74–91. https://ccrma.stanford.edu/~jos/pmudw/
51. Adrien, J.-M. (1991). The Missing Link: Modal Synthesis. In G. De Poli, A. Piccialli, & C. Roads (Eds.), *Representations of Musical Signals* (pp. 269–298). MIT Press. https://dl.acm.org/doi/10.5555/131150.131158
52. Morrison, A., & Rossing, T. D. (2007). Modes of Vibration and Sound Radiation from the Hang. *Archives of Acoustics*, 32(3), 551–560. https://acoustics.ippt.pan.pl/index.php/aa/article/download/709/627/
53. PANArt Hang Manufacturing Ltd. *The History of PANArt*. https://panart.ch/en/history/the-history-of-panart
54. Turchet, L. (2019). Smart Musical Instruments: Vision, Design Principles, and Future Directions. *IEEE Access*, 7, 8944–8963. https://doi.org/10.1109/ACCESS.2018.2876891
55. Turchet, L., et al. (2018). Internet of Musical Things: Vision and Challenges. *IEEE Access*, 6. https://doi.org/10.1109/ACCESS.2018.2872625
56. Wang, G. (2018). *Artful Design: Technology in Search of the Sublime*. Stanford University Press. https://artful.design/
57. Bit Shape. *TC-11* [iPad multitouch synthesizer]. https://www.bitshapesoftware.com/instruments/tc-11/
58. Sonosaurus. *ThumbJam* [iOS app; documentation]. https://thumbjam.com/docs.php
59. moForte. *GeoShred* (performance surface by Jordan Rudess). https://www.moforte.com/introducing-geoshred/
60. Alonso, M. *Samplr* [iPad app]. https://apps.apple.com/us/app/samplr/id560756420
61. elf audio. *Koala Sampler* [iOS/Android app]. https://koalasampler.com/
62. Ableton (2022). *Note* [iOS app]. https://www.ableton.com/en/note/
63. Artiphon. *Orba 2* [handheld synth, looper and MIDI controller; user documentation]. https://www.bhphotovideo.com/lit_files/1152273.pdf
64. Reactable Systems. *Reactable Mobile* [iOS app; legacy]. https://reactable.com/mobile/
65. Dinahmoe. *Plink* [multiplayer browser music]. https://experiments.withgoogle.com/plink-multiplayer-music-experience
66. Apple Inc. *CMDeviceMotion* (Core Motion documentation). https://developer.apple.com/documentation/coremotion/cmdevicemotion
67. Apple Inc. *Core Haptics* (documentation). https://developer.apple.com/documentation/corehaptics
68. Apple Inc. *MIDINetworkSession* (Core MIDI documentation). https://developer.apple.com/documentation/coremidi/midinetworksession
69. University of Michigan News. *iPhones are musical instruments in new course and ensemble* (Michigan Mobile Phone Ensemble). https://news.umich.edu/iphones-are-musical-instruments-in-new-course-and-ensemble/

*Link check (Dec 12, 2026): 63 of 75 links returned 200. Ten returned 403 or 202 from publisher or institutional bot protection (DOI/ACM/T&F/IEEE/Weimar/UMich), and the archived Spiegel page returned 429. All of these were confirmed through search. One Orba link failed DNS and was replaced. No 404 links are retained.*
