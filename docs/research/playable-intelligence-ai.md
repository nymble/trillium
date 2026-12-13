<!-- SPDX-FileCopyrightText: Copyright (c) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Playable Intelligence: AI in Motion-and-Touch Instruments and Multi-Human/AI Ensembles

*Trillium research paper 2 · Ambient Lab · prepared Dec 12, 2026 · builds on [Paper 1, "Motion and Touch Musical Instruments on Mobile Phones"](./phone-instruments-survey.md) (references to Paper 1's bibliography are written [S n])*

## Abstract

Paper 1 found that the best phone instruments succeed through *intelligent constraint*: a few legible gestures (tilt, strike, shake, trace, breath) are turned into constrained, beautiful output, and groups play well when they share a clock and a musical constraint rather than when the network is merely fast. This paper asks where artificial intelligence belongs in that picture. We set aside "prompt-to-track" generators, which make the listener a customer rather than a performer, and focus on real-time, playable instruments in which the human remains the source of every onset and every dynamic. We make four contributions. (1) A **timescale model** with four nested loops (tactile, gesture, phrase, form) and latency budgets grounded in perception studies, which tells a designer which AI techniques may act in which loop. (2) A **role map** that places four families of AI technique (interactive machine learning for mapping, neural and differentiable synthesis, symbolic and constraint-based co-composition, and machine listening with accompaniment) onto Paper 1's nine single-player paradigms (P1–P9) and five ensemble topologies (T1–T5). (3) A **problem/failure ledger**: what AI demonstrably helps (the mapping dimensionality problem, the floor-versus-ceiling trade-off, timbre on constrained hardware, harmonic glue in improvisation, adaptive access) and how it makes instruments worse (latency and jitter, loss of repeatability, loss of authorship, cognitive overload, cloud dependency), each with a design guard. (4) An **architecture for viable multi-human/AI ensembles** on phones, MIDI hardware and a local hub, with four AI roles (Glue/Conductor, Peer Player, Instrument Co-Pilot, Mediator), a separation of the sub-10 ms tactile loop from a 50–2000 ms musical-intelligence loop, legibility cues, and offline degradation. We close with a phased, offline-first roadmap for Trillium Sense, Trillium Zero and Trillium Base, in which v1 ships deterministic, rule-based and small interactive-ML features, and neural timbre and AI ensemble members arrive only after measured latency and repeatability gates are met.

## 1. Introduction: from intelligent constraint to playable intelligence

Paper 1 ended with a claim and a gap. The claim: from Music Mouse [S1] to Bloom [S3], Ocarina [S8] and echobo [S27], the bridge between toy and instrument is a musical constraint that lets novices sound good at once while gesture still matters. The gap: teachable (machine-learned) mappings [S46, S47] rarely appear in consumer apps, rich haptics are underused, and small co-located groups still need too much setup. Machine learning and AI agents speak directly to that gap, but they also threaten the qualities Paper 1 found essential: immediacy, transparency of mapping [S43], and the stable, low latency that intimate control requires [S41].

**Thesis.** AI improves a motion-and-touch instrument when it works *on the instrument* (its mapping, its timbre, its harmonic field, its accompaniment) at timescales slower than the player's touch, and when its behaviour is bounded, repeatable on request and legible. It makes an instrument worse when it sits *between* the gesture and the sound in the tactile loop, when it varies what a practised gesture produces, or when it needs a network round-trip. A useful shorthand is **"the human plays the notes; the AI tunes the instrument and keeps the room together."**

**What we exclude.** Text-to-music generators such as MusicGen [1] produce whole audio clips from prompts. They are impressive, but they are compositional rather than performative: the user does not play them in time. A more relevant recent development is the class of "live music models" that stream audio continuously under real-time steering (Magenta RealTime, released with open weights) [2]. These narrow the gap, but control remains at the level of style prompts rather than per-gesture onsets, and the models are large. We treat them as a possible *backing layer* (§4.4) rather than as an instrument, and we note that a hosted variant is a cloud dependency that conflicts with Trillium's offline-first rule.

**Method.** As in Paper 1, every new reference was located by search and verified against its publisher or archive record (Crossref metadata for DOIs, the arXiv API for preprints, NIME and HAL records for proceedings) on Dec 12, 2026. Numerical claims about latency are quoted from the cited studies. Claims about Trillium's own hardware are design targets, not measurements; we have not yet measured end-to-end latency on the Trillium stack (§8).

## 2. A timescale model for AI in instruments

### 2.1 What the perception literature allows

Four results bound the design space.
- **Intimate control.** Wessel and Wright recommend latency below about 10 ms with jitter below about 1 ms [S41].
- **Stability matters as much as size.** In a controlled study with a percussive digital instrument, Jack, Stockman and McPherson found no significant quality difference between 0 ms and a stable 10 ms, but 20 ms, and 10 ms with ±3 ms jitter, were both rated significantly worse on six quality measures; timing accuracy itself was not significantly affected [3].
- **Modality matters on glass.** For touchscreen button presses, the point of subjective simultaneity was 5 ms for tactile feedback, 19 ms for audio and 32 ms for visual feedback, and perceived quality dropped significantly between 70 and 100 ms for tactile or audio feedback [4]. Haptics therefore have the strictest budget of all.
- **Continuous gestures tolerate more.** For a gesture-controlled continuous instrument without tactile feedback (a virtual theremin), Mäki-Patola and Hämäläinen report that tolerance depends on the musical material, with slow passages masking considerably more latency than fast ones [5].
- **Ensembles have a "natural delay" plateau.** In Chafe, Cáceres and Gurevich's clapping study (one-way delays of 3–78 ms), delays corresponding to normal ensemble spacing gave the most stable synchrony, very short delays tended to accelerate, and longer delays produced increasing deceleration, with a second regime beginning near 28 ms [6]. Networked-music surveys reach consistent conclusions [7].

### 2.2 Four nested loops

| Loop | Timescale | What happens | Budget (target) | What AI may do here |
|---|---|---|---|---|
| L0 Tactile | 0–10 ms | Touch or impact → onset, velocity, haptic click | ≤10 ms mean, ≤1 ms jitter [S41]; haptic ≤5 ms PSS [4] | Only bounded, deterministic inference: a frozen small regressor or classifier with fixed cost, or none at all |
| L1 Gesture | 10–100 ms | Continuous modulation: tilt, pressure, slide, timbre morph | Stable more than small [3]; slow gestures tolerate more [5] | Interactive-ML mapping (frozen at play time), DDSP-style parameter control, gesture following |
| L2 Phrase | 100 ms – 2 s | Next note choice in a harmonic field, response phrases, groove | Quantised to the beat grid of a shared clock [S36] | Constraint engines, Markov/Transformer continuation, accompaniment, beat and chord tracking |
| L3 Form | 2 s – minutes | Sections, key changes, density, orchestration, ensemble balance | Announced ahead of time (legibility) | Conductor agents, scenario-driven improvisers, mix and spatial balance |

**Design rule 1.** A learned component may enter L0 only as a frozen function with a fixed worst-case cost that has been measured on the target device. Everything adaptive (training, sampling, search, listening) lives in L1–L3 and is applied at control-rate or beat boundaries.

**Design rule 2.** Anything the AI decides in L2–L3 is *scheduled*, not *immediate*: it lands on the next beat, bar or phrase boundary of the shared clock, exactly as Paper 1 recommended for group play over Link [S36]. This converts network and inference jitter (tens to hundreds of ms) into musical quantisation, which listeners hear as intention rather than lag.

### 2.3 Agency: who decides what

Rowe's classic distinction between systems that behave as an extended *instrument* and those that behave as a separate *player* [8] remains the clearest frame, and Tatar and Pasquier's typology of musical agents refines it by autonomy, memory and corpus [9]. We operationalise it as an **agency contract** for each Trillium instrument:
- The **human always owns** onset timing and dynamics in L0. No AI ever fires a note in place of a player's touch on the player's own instrument.
- The **AI may own**, when switched on and visibly indicated: pitch choice *within* a field the player has chosen (L2), timbre detail (L1), accompaniment voices (L2–L3), and ensemble-level balance (L3).
- **Every AI behaviour has an off switch and a "freeze" state** in which the instrument becomes fully deterministic, so practice transfers to performance.

This contract answers Morreale's question of "where the buck stops" for AI music systems [10]: authorship and responsibility stay with the performer, and the system's training data and behaviours are disclosed.

## 3. AI roles mapped onto Paper 1's paradigms

| Paper 1 paradigm | Most valuable AI role | Loop | Why it helps | Representative work |
|---|---|---|---|---|
| P1 Tilt and rotation | Teach-by-example mapping of attitude to many parameters | L1 | Replaces hand-built curves with a learned many-to-many mapping [S42] | [11, 12] |
| P2 Impact and tap | Strike classification (where, how hard, with what) feeding a modal or neural timbre | L0 frozen / L1 | Richer velocity and timbre from IMU transients | [13, 14] |
| P3 Shake and swing | Gesture following (phase and speed of a cyclic gesture) to drive tempo or density | L1–L2 | Turns tiring free shaking into a controllable rhythm source | [13] |
| P4 Continuous touch | Neural or differentiable timbre driven by pitch, loudness and touch area | L1 | Expressive timbre on a flat surface | [15, 16, 17] |
| P5 Breath and mic | Timbre transfer of voice or breath into an instrument | L1 | Any sound becomes playable timbre | [15, 18] |
| P6 Constrained grids | Adaptive scale masks that widen with skill | L3 | Keeps the floor low while raising the ceiling | [19] |
| P7 Harmony-constrained | Learned or constrained voice-leading behind a 2-DOF gesture (Music Mouse descendant) | L2 | Four-voice musicality from tilt alone, with style learnt from small corpora | [20, 21, 22] |
| P8 Generative canvas | Steerable generative process whose transition probabilities follow sensor energy | L2–L3 | Bloom-like beauty with player steering | [20, 23, 24] |
| P9 Graph-flow | Learned nodes inside a visible graph (a "Teach" node, a "Continue" node) | L1–L3 | AI becomes one inspectable module, not a black box | [25, 26] |

For the ensemble topologies, T1 (conducted) and T3 (role-split) gain most from an AI Conductor or Glue role, T2 (chamber) from an AI Peer Player, T4 (shared canvas) from a Mediator that balances many inputs, and T5 (crowd) from aggregation agents that summarise rather than mirror the crowd (§6).

## 4. Four families of AI technique

### 4.1 Interactive machine learning (IML) for gesture-to-sound mapping

**Problem addressed.** A phone exposes at least nine useful motion axes (attitude, rotation rate, user acceleration) plus multitouch position, area and velocity. Paper 1 showed that many-to-many mappings are the most engaging but the hardest to design [S42], and the mapping layer is where gestural control of synthesis is won or lost [27]; hand-editing a parameter matrix is the worst possible user experience for a "toy".

**The IML answer.** Fiebrink's Wekinator lets a performer demonstrate example pairs (gesture → desired sound parameters), train a model in seconds, play it, and immediately add or remove examples [S46]; [11]. Studies of Wekinator users found that they evaluated models chiefly by *playing* them and judged them on criteria other than accuracy, which reframes the model as a "meta-instrument" shaped by its player [28, 29, 30]. Françoise and Bevilacqua's mapping-by-demonstration uses probabilistic models (Gaussian mixture regression and hidden-Markov variants) to learn motion–sound relationships from a few demonstrations [12]. Caramiaux et al.'s Gesture Variation Follower tracks *which* gesture is being performed and *how* it varies (speed, scale, orientation) in real time [13], extending the Gesture Follower in Paper 1 [S47]. Work with muscle sensing (Donnarumma's Xth Sense) shows that the same approach scales from inertial to biophysical signals [31, 32]. Jourdan and Caramiaux's systematic review of machine learning for musical expression gives the field's current shape [33], and the "small-data mindset" argues that a handful of curated examples, rather than big data, is what gives artists control [34].

**Prediction as well as mapping.** Martin and Torresen's IMPS records a player's control data, trains a mixture-density recurrent network and uses it to continue or filter the player's gestures; they report that real-time predictive interaction is viable on single-board computers with small models trained on small datasets [25, 35]. That is directly relevant to Trillium Base, a Raspberry Pi 5 [36].

**Trillium design: "Teach".** A Teach mode on any phone instrument:
1. The player holds a pose or performs a motion and chooses a sound (a preset point, or "this, but brighter").
2. Three to ten demonstrations are recorded in under a minute.
3. A small model trains on-device: k-nearest-neighbour or a tiny multilayer perceptron for continuous regression, a nearest-template or HMM-style follower for discrete gestures. Training is seconds of CPU; inference is microseconds.
4. The model is **frozen, named and versioned** as part of the instrument configuration, so a practised mapping never drifts. Retraining is an explicit act.
5. The same model format runs on the phone and, where it fits, on the T0's microcontroller using an embedded runtime such as TensorFlow Lite Micro [37], honouring Paper 1's principle of one mapping layer shared by phone and hardware.

### 4.2 Neural and differentiable synthesis on the edge

**Problem addressed.** Physical and modal models give convincing handpans cheaply (Paper 1 §3.10), but rich, learnable timbre on a phone has been hard. Fully neural waveform models such as the WaveNet autoencoder behind NSynth [38] were far from real time on a phone.

**Differentiable DSP.** DDSP places classic signal-processing components (harmonic oscillators, filtered noise, reverb) inside a trainable network, so a small network predicts synthesiser *controls* from pitch and loudness instead of predicting every sample [15]. The result is efficient and interpretable, and it enables timbre transfer (sing or hum, hear a violin). Magenta packaged it as a free plugin, DDSP-VST [18]. Hayes et al.'s review maps the wider DDSP literature [39]. Two strands matter for Trillium:
- **Timbre remapping.** Shier et al. map timbral variation in an acoustic input (snare drum strokes) onto the parameters of a differentiable drum synthesiser in real time [14]. The same idea maps *strike features from the IMU and touch* onto modal parameters.
- **Differentiable modal resonators.** Diaz et al. train a network to output banks of IIR modal resonators for a given shape and material, using an audio-domain loss, pointing toward modal models learnt from recordings [40].

**Latent-space neural synthesis.** RAVE, a variational autoencoder with multiband decomposition and adversarial fine-tuning, generates 48 kHz audio fast enough for real time on a laptop CPU and exposes a latent space that a gesture can steer [16]. Streaming convolutions make such models usable in buffer-based audio engines [41], and nn~ hosts them in Max and Pure Data [26]; Neutone provides an SDK for wrapping neural audio models as plugins [42]. However, Caspe et al. show that latency and jitter in these models come from specific architectural choices, and that RAVE-style models are often too slow for intimate control; their redesigned BRAVE reduces latency while keeping timbre-transfer quality [17].

**Honest constraint.** Core ML runs models on the iPhone's CPU, GPU and Neural Engine [43], and Apple has published guidance for deploying Transformers efficiently on the Neural Engine [44]. We found no published, measured guarantee that Neural Engine inference can meet a per-buffer audio deadline with sub-millisecond jitter, so Trillium must not place a neural model on the real-time audio thread until it has been measured on device. The safe pattern is **"neural at design time, DSP at play time"**: learn modal frequencies, decays and coupling for a handpan (or DDSP controls for a timbre) offline or at a control rate, then render with a deterministic modal bank in L0.

### 4.3 Symbolic co-composition and harmonic constraint engines

**Problem addressed.** Paper 1's P7 and P8 (Music Mouse; Bloom, Trope, Scape, Reflection) succeed because rules supply musical knowledge. Hand-written rules are rigid; free-running learned models steal agency.

**Steerable statistics.** Pachet and Roy's Markov constraints show how to generate sequences that both follow a learnt style and satisfy hard constraints (stay in key, end on the tonic, match a rhythm) [20]. This is the right formal tool for a phone instrument: a sensor stream steers the probabilities, and the constraint layer guarantees "no wrong notes".

**Learnt harmony and continuation.** Coconet learns counterpoint with a convolutional model and Gibbs-style infilling, so it can harmonise around fixed notes the player chose [21]. MusicVAE learns a latent space of phrases in which interpolation is musical [23]; GrooVAE learns to humanise drum timing and dynamics [45]; Music Transformer models long-range structure [46]. Sequence Tutor shows how reinforcement learning with music-theory rewards can be combined with a learnt prior while staying close to the data distribution through KL control [24].

**The Piano Genie pattern.** Piano Genie lets a non-musician improvise on an 88-key piano with eight buttons: a recurrent autoencoder with a discrete bottleneck decodes button sequences into plausible piano music in real time [22]. It is the clearest example of the agency contract: the human owns *when* and roughly *where* (up or down), and the model owns the exact pitch. That is precisely Music Mouse's 1:many logic [S1] with learnt rather than hand-written rules.

**Trillium design: graph-flow with learnt nodes.** Paper 1 proposed a small node graph (sources, rules or probabilistic nodes, voices) behind named presets. AI enters as nodes:
- *Field* node: the current key, mode and chord, with optional learnt progressions.
- *Choose* node: maps a player's onset plus coarse contour (tilt up or down) to a pitch drawn from the field, Piano-Genie style, with a deterministic seed per configuration.
- *Continue* node: a constrained Markov or small sequence model that adds echoes and answers between the player's notes, its density tied to motion energy (Bloom's loop decay [S3], made responsive).
- *Temperature* is a player-facing "adventure" control, and zero temperature is fully deterministic.

### 4.4 Machine listening, accompaniment and improvising partners

**Lineage.** Score following began with Dannenberg's on-line accompaniment algorithm [47] and continued in Raphael's probabilistic Music Plus One [48] and Cont's anticipatory Antescofo [49]. Improvising partners took a different path: George Lewis's *Voyager* is a "virtual improvising orchestra" that listens to and answers a human improviser while also pursuing its own behaviour [50]; Biles's GenJam traded fours with a human soloist using evolved phrases [51]; Pachet's Continuator learns a player's style in real time with variable-order Markov models and answers in turn [52]; IRCAM's OMax used the factor oracle to recombine a live performer's material [53], leading to DYCI2, which merges free, reactive and scenario-based generation [54], and to Somax2, a reactive multi-agent co-improvisation environment driven by a corpus and live listening [55, 56]. Robotic musicianship adds physical, visible gesture to such agents [57].

**Consumer descendants.** Google's A.I. Duet answered a player's phrases with neural continuations in a browser [58]. Apple's Logic Pro Session Players provide AI-driven drum, bass and keyboard parts that follow a chord track [59]. Live music models now stream continuous audio under real-time steering [2].

**Listening on-device.** The building blocks are mature: onset detection [60], online beat and downbeat tracking with causal models [61], and, for Trillium, a shortcut that audio-only systems lack: **the phones already send symbolic events**. When every human instrument emits MIDI or OSC, the AI listens to exact onsets, pitches and velocities without audio analysis, and audio listening is needed only for acoustic players.

## 5. What AI solves, and where it makes instruments worse

### 5.1 Problems AI demonstrably helps with

| Problem | AI mechanism | Evidence | Residual risk |
|---|---|---|---|
| Mapping dimensionality (many sensor axes → expressive sound space) | IML regression and gesture following | [28, 12, 13] | Model drift if retrained silently → freeze and version |
| Low floor vs high ceiling (and wide walls) | Constrained generation whose constraints relax with skill | [19, 20, 22]; [S41, S44] | Novices plateau if the AI does too much → adjustable assistance |
| Rich timbre on constrained hardware | DDSP / modal parameters learnt offline, rendered by DSP | [15, 40, 39] | Neural inference on the audio thread → forbidden until measured |
| Harmonic and rhythmic glue in group improvisation | Shared harmonic field, accompaniment, Continuator-style answers | [62, 52, 55] | Homogenisation; AI dominating → role limits, density caps |
| Adaptive access for players with different bodies and abilities | Teach-by-example remapping to any movement the player can make | [63, 29] | Over-promising clinical value → claim access, not therapy |

### 5.2 Failure modes and guards

| Failure mode | How it appears | Guard |
|---|---|---|
| Latency and jitter | Stable 10 ms is acceptable, 20 ms or jittered 10 ms is not [3]; haptic PSS ≈ 5 ms [4] | Nothing adaptive in L0; L2–L3 decisions scheduled to the beat grid (§2.2) |
| Non-determinism | "It doesn't do what I practised" | Seeded randomness per configuration; a Freeze switch; versioned Teach models; record-and-replay of AI decisions |
| Loss of authorship and agency | AI fires notes the player didn't ask for | Agency contract (§2.3); AI voices are separate, labelled and mutable |
| Visual and cognitive overload | Menus of AI parameters; chatty text | One "adventure" control per instrument; no AI-written text on the instrument or album display (a standing Trillium rule) |
| Cloud dependency | Instrument breaks offline; privacy exposure | All inference on the phone, the T0 or Trillium Base; any online feature is optional, off by default, and needs approval under Trillium's offline-first policy |
| Data and ethics | Models trained on others' music without consent | Train on the player's own demonstrations and on licensed or self-made corpora [34, 10] |

## 6. Viable multi-human + AI ensembles

### 6.1 Evidence from human–AI ensembles

Three findings anchor the design. First, in controlled studies of free-improvising touch-screen ensembles, Martin et al. broadcast harmonic interface changes either through a shared button or through an agent that detected ensemble-level gestural change: the button improved performers' ratings, the agent produced longer performances, and a **mixed-initiative** design that interleaved the two was preferred [62]. Second, McCormack et al. showed that an AI improviser displaying its *confidence* through a simple animated face changed how humans experienced the performance: displaying its true confidence increased performers' reported flow [64]. Third, robotic musicianship research shows that visible, anticipatory gesture lets humans coordinate with machine players [57], and spectator-experience research shows that the *legibility* of manipulations and effects shapes how audiences read an interface [65]. Weinberg's interconnected-musical-networks framework [S35] supplies the social axes (centralised vs decentralised, process- vs structure-centred).

### 6.2 Four AI roles in a human group

| Role | What it does | Loops | Best topologies (Paper 1) | Precedents |
|---|---|---|---|---|
| (a) Glue / Conductor-Clock | Holds tempo and phase, proposes the harmonic field and section changes, balances dynamics and spatial mix | L2–L3 | T1 conducted, T3 role-split, T5 crowd | echobo master chords [S27]; Link [S36]; Martin's ensemble agent [62] |
| (b) Peer Player | Takes solos, trades fours, answers phrases | L2 | T2 chamber | Voyager [50]; GenJam [51]; Continuator [52]; Somax2 [55] |
| (c) Instrument Co-Pilot | Lives inside one player's phone: Teach mappings, pitch choice within the field, timbre | L1–L2 | All | Wekinator [11]; Piano Genie [22]; IMPS [25] |
| (d) Mediator / Translator | Bridges skill levels (simplifies a novice's input, widens an expert's) and media (acoustic ↔ MIDI ↔ phone) | L1–L3 | T3, T4 shared canvas | DYCI2 scenarios [54]; timbre remapping [14]; accessible instruments [63] |

A viable group uses **at most one Glue agent** (two conductors fight), any number of Co-Pilots (one per human, private to that human), and Peer Players only when the group invites them, with a visible seat.

### 6.3 Hard systems problems and concrete solutions

**Listening and turn-taking without the cloud.** Every phone and T0 already emits symbolic events, so the hub listens to MIDI or OSC streams directly; audio onset and beat tracking [60, 61] is added only for acoustic instruments. Turn-taking is modelled as an explicit state ("listening", "answering", "comping", "resting") that is visible to the humans, and the Peer Player answers only in gaps detected by an activity threshold, as the Continuator does [52].

**Shared state and clock.** Ableton Link supplies tempo, beat and phase with no master [S36]; RTP-MIDI with its recovery journal [S37] carries notes to Trillium Base or a DAW; BLE-MIDI [S38] links phone and T0; OSC [S39] carries the *field state*: key, mode, current chord, section, density target and the AI's announced intentions. Every device renders its own sound locally (Paper 1 §4.3), so network latency affects coordination, not touch response.

**Latency budget separation.** The tactile loop (L0, ≤10 ms) is entirely inside each phone or T0. The musical-intelligence loop (L2–L3, roughly 50–2000 ms) runs on the phone or on Trillium Base. Its outputs are timestamped for a future beat on the Link timeline, so a 150 ms inference spike costs nothing audible if the decision was due one beat ahead. Chafe's plateau results [6] suggest that when humans *do* hear each other over the network (for example, through one speaker on the hub), one-way delays should stay near the "natural" range of an ensemble on a stage.

**Legibility.** Following [64, 57, 65], the AI announces before it acts:
- a **lookahead lane** on each phone shows the next chord or section one bar ahead;
- the Peer Player has a visible **seat** (a lobe of the Trillium three-lobed motif) that glows while it is about to play and dims when it yields;
- **haptic cues** mark downbeats and announced changes, within the haptic budget;
- **confidence** is shown honestly, and never with words.

**Graceful degradation.** If the hub disappears, phones fall back to Link-only play with the last field state; if Link is lost, each phone keeps playing alone with its local Co-Pilot; nothing requires the internet at any point. AI agents fail *silent*, never *loud*: a crashed agent drops out of the mix rather than holding notes.

### 6.4 Reference architecture

| Tier | Runs | AI on this tier | Transport |
|---|---|---|---|
| Trillium Zero (MCU) | Sensor fusion [S48], onset detection, MIDI out | Optional frozen tinyML gesture classifier [37] | BLE-MIDI, USB-MIDI |
| Phone (Trillium Sense) | Touch and motion capture, mapping, local synth (modal, sample, DDSP-controlled), haptics | Co-Pilot: Teach models, Choose node, timbre parameters; Core ML at control rate [43] | Link, RTP-MIDI, OSC, BLE-MIDI |
| Trillium Base (Raspberry Pi 5) | Hub: Link peer, field-state service, recorder, room speaker | Glue/Conductor, Peer Player (Markov or small sequence models, IMPS-class predictors [25]), Mediator, optional audio listening | Link, RTP-MIDI, OSC over local Wi-Fi or Ethernet |
| Mac (optional) | Training and design-time model building | Offline training of modal or DDSP parameters, corpus agents (Somax2-class [55]), heavier models | Files; local network |

The Raspberry Pi 5's quad-core 2.4 GHz Cortex-A76 [36] is comfortably sufficient for symbolic agents and small predictive networks, consistent with IMPS's single-board results [25]; real-time neural *audio* on it is not assumed and would need measurement.

## 7. Roadmap for Trillium

### 7.1 Phases

| Phase | Ships | AI content | Gate to the next phase |
|---|---|---|---|
| v1 "Playable" (2027 H1; NAMM soft launch, NIME demo) | Handpan (modal), Motion mapper, Mouse-mode harmony, a Bloom-like generative canvas, Jam over Link with a conductor phone | Deterministic rules; seeded constrained randomness; Teach mode with k-NN or tiny MLP, frozen and versioned; no neural audio | Measured touch-to-sound and touch-to-haptic latency and jitter on target iPhones; Teach usability test |
| v2 "Co-Pilot and Glue" | Choose and Continue nodes; Base as Glue/Conductor and Continuator-style Peer Player; T0 tinyML gesture option; learnt modal parameters for new handpan types | Constrained Markov and small sequence models on phone and Base; design-time neural modal fitting [40]; IMPS-class predictors | Repeatability test (same input → same output with Freeze); agency questionnaire; offline-only run of a full ensemble session |
| v3 "Ensemble" | Multi-phone ensembles with all four AI roles; neural timbre on device if gates pass; Somax2-class corpus partner on Base or Mac | DDSP-style or BRAVE-class timbre only after on-device latency measurement [17]; Mediator role for mixed-skill groups | Public study (for example a NIME paper) on multi-human/AI play |

### 7.2 Evaluation plan

- **Latency:** touch → audio and touch → haptic, mean and jitter, per device, against the targets in §2.2, using a contact microphone and high-speed capture.
- **Repeatability:** replay recorded sensor streams through each configuration and compare outputs; with Freeze on, outputs must be identical.
- **Agency and flow:** short post-play questionnaires adapted from Martin et al. [62] and McCormack et al. [64], plus time-to-first-musical-phrase for novices.
- **Ensemble viability:** session length, turn-taking balance and the proportion of AI-initiated events, measured with and without the AI roles (a mixed-initiative comparison in the spirit of [62]).

### 7.3 Novelty for Trillium

No system we surveyed combines (i) one teachable mapping layer shared by a phone and open MCU hardware, (ii) an explicit agency contract with a Freeze switch, (iii) symbolic, on-device listening across an ensemble of phones with a local hub, and (iv) offline-first operation as a hard rule. Individually these ideas have strong precedents; together they define a credible research and product position.

## 8. Self-review and limitations

- **Self-review (Dec 12, 2026).** Each claim attributed to a cited work was checked against the work's abstract or text; numerical latency results were quoted from the primary papers (Jack et al., Kaaresoja et al., Chafe et al.) rather than secondary summaries. Claims we could not support with a source were removed or labelled as design targets, including any statement about Neural Engine audio-thread latency.
- **No measurements yet.** Latency, CPU and battery figures for the Trillium stack are not measured; the budgets in §2.2 are targets drawn from the literature.
- **Hardware specifics.** We state no microcontroller memory or compute figures for Trillium Zero; whether a given tinyML model fits must be checked against the actual board.
- **Fast-moving field.** Live music models and on-device runtimes change quickly; statements about them reflect sources as of Dec 12, 2026.
- **Scope.** Coverage favours NIME, ICMC, CHI, ISMIR and ML venues in English. Ethical, legal and labour questions about generative music are noted but not analysed in depth [10].
- **Survey, not experiment.** The roadmap's value depends on the evaluation plan in §7.2.

## 9. Conclusion

AI makes motion-and-touch instruments better when it shapes the instrument rather than replacing the player: teachable mappings tame the dimensionality of phone sensors, design-time neural models give cheap DSP richer timbre, constraint engines turn two degrees of freedom into musical harmony without stealing onsets, and listening agents hold a group together on a shared clock. It makes them worse when it adds latency or jitter to touch, varies a practised gesture's result, hides its intentions or needs the cloud. For Trillium the practical path is clear: ship v1 as a deterministic, beautiful and teachable instrument; add Co-Pilot and Glue roles on the phone and on Trillium Base; and admit neural timbre and AI ensemble partners only when measurements show they keep the human the one who plays.

## Bibliography (new references, verified Dec 12, 2026)

References written [S n] are entries in [Paper 1's bibliography](./phone-instruments-survey.md#bibliography-verified-dec-12-2026) (for example [S36] Ableton Link, [S41] Wessel and Wright, [S46] Wekinator NIME 2009).

1. Copet, J., Kreuk, F., Gat, I., Remez, T., Kant, D., Synnaeve, G., Adi, Y., & Défossez, A. (2023). Simple and Controllable Music Generation (MusicGen). *NeurIPS 2023*. arXiv:2306.05284. https://arxiv.org/abs/2306.05284
2. Lyria Team, Caillon, A., McWilliams, B., et al. (2025). Live Music Models (Magenta RealTime). arXiv:2508.04651. https://arxiv.org/abs/2508.04651
3. Jack, R. H., Stockman, T., & McPherson, A. (2016). Effect of Latency on Performer Interaction and Subjective Quality Assessment of a Digital Musical Instrument. *Proc. Audio Mostly 2016*, 116–123. https://doi.org/10.1145/2986416.2986428
4. Kaaresoja, T., Brewster, S., & Lantz, V. (2014). Towards the Temporally Perfect Virtual Button: Touch-Feedback Simultaneity and Perceived Quality in Mobile Touchscreen Press Interactions. *ACM Transactions on Applied Perception*, 11(2), 1–25. https://eprints.gla.ac.uk/104653/
5. Mäki-Patola, T., & Hämäläinen, P. (2004). Latency Tolerance for Gesture Controlled Continuous Sound Instrument without Tactile Feedback. *Proc. ICMC 2004*, Miami, 409–416. https://users.aalto.fi/~hamalap5/publications/icmcarticlefinal10.pdf
6. Chafe, C., Cáceres, J.-P., & Gurevich, M. (2010). Effect of Temporal Separation on Synchronization in Rhythmic Performance. *Perception*, 39(7), 982–992. https://ccrma.stanford.edu/~cc/pub/pdf/temporal-separation-perception.pdf
7. Rottondi, C., Chafe, C., Allocchio, C., & Sarti, A. (2016). An Overview on Networked Music Performance Technologies. *IEEE Access*, 4, 8823–8843. https://doi.org/10.1109/ACCESS.2016.2628440
8. Rowe, R. (1993). *Interactive Music Systems: Machine Listening and Composing*. MIT Press. https://wp.nyu.edu/robert_rowe/2016/01/07/interactive-music-systems-mit-press-1993-online/
9. Tatar, K., & Pasquier, P. (2019). Musical Agents: A Typology and State of the Art Towards Musical Metacreation. *Journal of New Music Research*, 48(1), 56–105. https://doi.org/10.1080/09298215.2018.1511736
10. Morreale, F. (2021). Where Does the Buck Stop? Ethical and Political Issues with AI in Music Creation. *Transactions of the International Society for Music Information Retrieval*, 4(1), 105–113. https://doi.org/10.5334/tismir.86
11. Fiebrink, R. *Wekinator: Software for real-time, interactive machine learning* [open-source software]. https://doc.gold.ac.uk/~mas01rf/Wekinator/
12. Françoise, J., & Bevilacqua, F. (2018). Motion-Sound Mapping through Interaction: An Approach to User-Centered Design of Auditory Feedback Using Machine Learning. *ACM Transactions on Interactive Intelligent Systems*, 8(2), 1–30. https://doi.org/10.1145/3211826
13. Caramiaux, B., Montecchio, N., Tanaka, A., & Bevilacqua, F. (2014). Adaptive Gesture Recognition with Variation Estimation for Interactive Systems. *ACM Transactions on Interactive Intelligent Systems*, 4(4), 1–34. https://doi.org/10.1145/2643204
14. Shier, J., Saitis, C., Robertson, A., & McPherson, A. (2024). Real-time Timbre Remapping with Differentiable DSP. *Proc. NIME 2024*, Utrecht, 377–385. https://nime.org/proc/nime2024_55/
15. Engel, J., Hantrakul, L., Gu, C., & Roberts, A. (2020). DDSP: Differentiable Digital Signal Processing. *Proc. ICLR 2020*. arXiv:2001.04643. https://arxiv.org/abs/2001.04643
16. Caillon, A., & Esling, P. (2021). RAVE: A Variational Autoencoder for Fast and High-Quality Neural Audio Synthesis. arXiv:2111.05011. https://arxiv.org/abs/2111.05011
17. Caspe, F., Shier, J., Sandler, M., Saitis, C., & McPherson, A. (2025). Designing Neural Synthesizers for Low-Latency Interaction (BRAVE). Accepted to *Journal of the Audio Engineering Society*. arXiv:2503.11562. https://arxiv.org/abs/2503.11562
18. Google Magenta (2022). *DDSP-VST: Neural Audio Synthesis for All* [blog and open-source plugin]. https://magenta.withgoogle.com/ddsp-vst-blog
19. Resnick, M., & Silverman, B. (2005). Some Reflections on Designing Construction Kits for Kids. *Proc. Interaction Design and Children (IDC) 2005*, 117–122. https://doi.org/10.1145/1109540.1109556
20. Pachet, F., & Roy, P. (2011). Markov Constraints: Steerable Generation of Markov Sequences. *Constraints*, 16(2), 148–172. https://doi.org/10.1007/s10601-010-9101-4
21. Huang, C.-Z. A., Cooijmans, T., Roberts, A., Courville, A., & Eck, D. (2017). Counterpoint by Convolution (Coconet). *Proc. ISMIR 2017*. arXiv:1903.07227. https://arxiv.org/abs/1903.07227
22. Donahue, C., Simon, I., & Dieleman, S. (2019). Piano Genie. *Proc. ACM IUI 2019*. arXiv:1810.05246. https://arxiv.org/abs/1810.05246
23. Roberts, A., Engel, J., Raffel, C., Hawthorne, C., & Eck, D. (2018). A Hierarchical Latent Vector Model for Learning Long-Term Structure in Music (MusicVAE). *Proc. ICML 2018*. arXiv:1803.05428. https://arxiv.org/abs/1803.05428
24. Jaques, N., Gu, S., Bahdanau, D., Hernández-Lobato, J. M., Turner, R. E., & Eck, D. (2017). Sequence Tutor: Conservative Fine-Tuning of Sequence Generation Models with KL-control. *Proc. ICML 2017*. arXiv:1611.02796. https://arxiv.org/abs/1611.02796
25. Martin, C. P., & Torresen, J. (2019). An Interactive Musical Prediction System with Mixture Density Recurrent Neural Networks. *Proc. NIME 2019*, Porto Alegre. https://arxiv.org/abs/1904.05009
26. ACIDS-IRCAM. *nn~: real-time neural audio (TorchScript) for Max/MSP and Pure Data* [open-source software]. https://github.com/acids-ircam/nn_tilde
27. Wanderley, M. M., & Depalle, P. (2004). Gestural Control of Sound Synthesis. *Proceedings of the IEEE*, 92(4), 632–644. https://doi.org/10.1109/JPROC.2004.825882
28. Fiebrink, R., Cook, P. R., & Trueman, D. (2011). Human Model Evaluation in Interactive Supervised Learning. *Proc. ACM CHI 2011*, 147–156. https://doi.org/10.1145/1978942.1978965
29. Fiebrink, R. (2017). Machine Learning as Meta-Instrument: Human-Machine Partnerships Shaping Expressive Instrumental Creation. In T. Bovermann et al. (Eds.), *Musical Instruments in the 21st Century* (pp. 137–151). Springer. https://doi.org/10.1007/978-981-10-2951-6_10
30. Fiebrink, R., & Caramiaux, B. (2018). The Machine Learning Algorithm as Creative Musical Tool. In R. T. Dean & A. McLean (Eds.), *The Oxford Handbook of Algorithmic Music*. Oxford University Press. Preprint arXiv:1611.00379. https://arxiv.org/abs/1611.00379
31. Donnarumma, M. (2011). Xth Sense: A Study of Muscle Sounds for an Experimental Paradigm of Musical Performance. *Proc. ICMC 2011*, Huddersfield. https://marcodonnarumma.com/publications/marco-donnarumma_xth-sense_a-study-of-muscle-sounds_ICMC2011.pdf
32. Caramiaux, B., Donnarumma, M., & Tanaka, A. (2015). Understanding Gesture Expressivity through Muscle Sensing. *ACM Transactions on Computer-Human Interaction*, 21(6), 1–26. https://doi.org/10.1145/2687922
33. Jourdan, T., & Caramiaux, B. (2023). Machine Learning for Musical Expression: A Systematic Literature Review. *Proc. NIME 2023*, Mexico City. https://nime.org/proc/nime2023_46/
34. Vigliensoni, G., Perry, P., & Fiebrink, R. (2022). A Small-Data Mindset for Generative AI Creative Work. *Generative AI and HCI Workshop, CHI 2022*. https://doi.org/10.5281/zenodo.7086326
35. Martin, C. P., Ellefsen, K. O., & Torresen, J. (2018). Deep Predictive Models in Interactive Music. arXiv:1801.10492. https://arxiv.org/abs/1801.10492
36. Raspberry Pi Ltd. *Raspberry Pi 5* (product page and specifications). https://www.raspberrypi.com/products/raspberry-pi-5/
37. David, R., Duke, J., Jain, A., Janapa Reddi, V., Jeffries, N., Li, J., Kreeger, N., Nappier, I., Natraj, M., Regev, S., Rhodes, R., Wang, T., & Warden, P. (2021). TensorFlow Lite Micro: Embedded Machine Learning on TinyML Systems. *Proc. MLSys 2021*. arXiv:2010.08678. https://arxiv.org/abs/2010.08678
38. Engel, J., Resnick, C., Roberts, A., Dieleman, S., Eck, D., Simonyan, K., & Norouzi, M. (2017). Neural Audio Synthesis of Musical Notes with WaveNet Autoencoders. *Proc. ICML 2017*. arXiv:1704.01279. https://arxiv.org/abs/1704.01279
39. Hayes, B., Shier, J., Fazekas, G., McPherson, A., & Saitis, C. (2024). A Review of Differentiable Digital Signal Processing for Music and Speech Synthesis. *Frontiers in Signal Processing*, 3. https://doi.org/10.3389/frsip.2023.1284100
40. Diaz, R., Hayes, B., Saitis, C., Fazekas, G., & Sandler, M. (2023). Rigid-Body Sound Synthesis with Differentiable Modal Resonators. *Proc. IEEE ICASSP 2023*. arXiv:2210.15306. https://arxiv.org/abs/2210.15306
41. Caillon, A., & Esling, P. (2022). Streamable Neural Audio Synthesis With Non-Causal Convolutions. *Proc. DAFx 2022*. arXiv:2204.07064. https://arxiv.org/abs/2204.07064
42. Mitcheltree, C., Teleaga, B., Fyfe, A., Masuda, N., Schäfer, M., Bradic, A., & Tokui, N. (2025). Neutone SDK: An Open Source Framework for Neural Audio Processing. AES International Conference on AI and Machine Learning for Audio. arXiv:2508.09126. https://arxiv.org/abs/2508.09126
43. Apple Inc. *Core ML* (developer documentation). https://developer.apple.com/documentation/coreml
44. Apple Machine Learning Research (2022). *Deploying Transformers on the Apple Neural Engine*. https://machinelearning.apple.com/research/neural-engine-transformers
45. Gillick, J., Roberts, A., Engel, J., Eck, D., & Bamman, D. (2019). Learning to Groove with Inverse Sequence Transformations (GrooVAE). *Proc. ICML 2019*, PMLR 97, 2269–2279. https://arxiv.org/abs/1905.06118
46. Huang, C.-Z. A., Vaswani, A., Uszkoreit, J., Shazeer, N., Simon, I., Hawthorne, C., Dai, A. M., Hoffman, M. D., Dinculescu, M., & Eck, D. (2018). Music Transformer. arXiv:1809.04281 (ICLR 2019). https://arxiv.org/abs/1809.04281
47. Dannenberg, R. B. (1984). An On-Line Algorithm for Real-Time Accompaniment. *Proc. ICMC 1984*, Paris (published 1985), 193–198. https://www.cs.cmu.edu/~rbd/papers/icmc84accomp.pdf
48. Raphael, C. (2010). Music Plus One and Machine Learning. *Proc. ICML 2010* (invited applications paper), 21–28. https://icml.cc/Conferences/2010/papers/904.pdf
49. Cont, A. (2008). ANTESCOFO: Anticipatory Synchronization and Control of Interactive Parameters in Computer Music. *Proc. ICMC 2008*, Belfast. https://hal.science/hal-00694803
50. Lewis, G. E. (2000). Too Many Notes: Computers, Complexity and Culture in *Voyager*. *Leonardo Music Journal*, 10, 33–39. https://doi.org/10.1162/096112100570585
51. Biles, J. A. (1994). GenJam: A Genetic Algorithm for Generating Jazz Solos. *Proc. ICMC 1994*, Aarhus. https://genjam.org/wp-content/uploads/2019/07/bilesicmc94.pdf
52. Pachet, F. (2003). The Continuator: Musical Interaction With Style. *Journal of New Music Research*, 32(3), 333–341. https://doi.org/10.1076/jnmr.32.3.333.16861
53. Assayag, G., Bloch, G., Chemillier, M., Cont, A., & Dubnov, S. (2006). OMax Brothers: A Dynamic Topology of Agents for Improvization Learning. *Proc. 1st ACM Workshop on Audio and Music Computing Multimedia*, 125–132. https://doi.org/10.1145/1178723.1178742
54. Nika, J., Déguernel, K., Chemla-Romeu-Santos, A., Vincent, E., & Assayag, G. (2017). DYCI2 Agents: Merging the "Free", "Reactive", and "Scenario-Based" Music Generation Paradigms. *Proc. ICMC 2017*, Shanghai. https://hal.science/hal-01583089
55. Borg, J., Assayag, G., & Malt, M. (2022). Somax 2: A Reactive Multi-Agent Environment for Co-Improvisation. *Proc. Sound and Music Computing (SMC) 2022*. https://hal.science/hal-04001271v2
56. Assayag, G., Bonnasse-Gahot, L., & Borg, J. (2022). Cocreative Interaction: Somax2 and the REACH Project. *Computer Music Journal*, 46(4), 7–25. https://doi.org/10.1162/comj_a_00662
57. Bretan, M., & Weinberg, G. (2016). A Survey of Robotic Musicianship. *Communications of the ACM*, 59(5), 100–109. https://doi.org/10.1145/2818994
58. Mann, Y., & Google Creative Lab (2016). *A.I. Duet* [web experiment built with Magenta]. https://experiments.withgoogle.com/ai/ai-duet/view/
59. Apple Inc. (2024, May). *Logic Pro takes music-making to the next level with new AI features* (Session Players) [press release]. https://www.apple.com/newsroom/2024/05/logic-pro-takes-music-making-to-the-next-level-with-new-ai-features/
60. Bello, J. P., Daudet, L., Abdallah, S., Duxbury, C., Davies, M., & Sandler, M. B. (2005). A Tutorial on Onset Detection in Music Signals. *IEEE Transactions on Speech and Audio Processing*, 13(5), 1035–1047. https://doi.org/10.1109/TSA.2005.851998
61. Heydari, M., Cwitkowitz, F., & Duan, Z. (2021). BeatNet: CRNN and Particle Filtering for Online Joint Beat, Downbeat and Meter Tracking. *Proc. ISMIR 2021*. arXiv:2108.03576. https://arxiv.org/abs/2108.03576
62. Martin, C., Gardner, H., Swift, B., & Martin, M. (2016). Intelligent Agents and Networked Buttons Improve Free-Improvised Ensemble Music-Making on Touch-Screens. *Proc. ACM CHI 2016*, 2295–2306. https://doi.org/10.1145/2858036.2858269
63. Frid, E. (2019). Accessible Digital Musical Instruments—A Review of Musical Interfaces in Inclusive Music Practice. *Multimodal Technologies and Interaction*, 3(3), 57. https://doi.org/10.3390/mti3030057
64. McCormack, J., Gifford, T., Hutchings, P., Llano Rodriguez, M. T., Yee-King, M., & d'Inverno, M. (2019). In a Silent Way: Communication Between AI and Improvising Musicians Beyond Sound. *Proc. ACM CHI 2019*, 1–11. https://doi.org/10.1145/3290605.3300268
65. Reeves, S., Benford, S., O'Malley, C., & Fraser, M. (2005). Designing the Spectator Experience. *Proc. ACM CHI 2005*, 741–750. https://doi.org/10.1145/1054972.1055074

*Verification (Dec 12, 2026): metadata for every DOI was checked against Crossref, every arXiv entry against the arXiv API, and proceedings entries against NIME, HAL, ICMC or author-hosted records. Link check: 43 of 65 links returned HTTP 200 to an automated client; 19 publisher DOI links returned 403 or 202 (publisher bot protection: ACM, IEEE, Taylor & Francis, MIT Press, Zenodo), and each of those was confirmed through Crossref metadata and search results; 3 Apple and Raspberry Pi pages were confirmed by direct page fetch. No link returned 404.*
