#pragma once
typedef struct Engine Engine;
Engine *bs_new(void);
void bs_free(Engine *engine);
// Called before the render thread starts. 0 disables AutoEQ.
void bs_model(Engine *engine, int model);
void bs_prepare(Engine *engine, double sampleRate);
void bs_process(Engine *engine, float *interleaved, int frames);
void bs_set(Engine *engine, int band, float gain);
// 0 correction %, 1 bass %, 2 width %, 3 clarity %, 4 dynamic EQ %,
// 5 crossfeed %, 6 loudness %, 7 positive ceiling margin (dB),
// 8 original, 9 device volume scalar (-1 if unavailable).
void bs_control(Engine *engine, int param, float value);
float bs_level(Engine *engine, int band);
float bs_reduction(Engine *engine);
float bs_peak(Engine *engine);
float bs_dynamic(Engine *engine);
int bs_delay(Engine *engine);
// Audio Engine 4. Frequency in Hz, gain in dB, q = bandwidth factor.
// Shape 0 bell, 1 low shelf, 2 high shelf. Scope 0 stereo, 1 mid, 2 side.
void bs_band(Engine *engine,int index,int kind,int scope,int hz,float db,float q);
// Sony boost telemetry in dB, mapped to either six or ten bands.
void bs_sony(Engine *engine,int index,int count,float db);
// Exclude the ten graphic bands from automatic Sony boost compensation.
void bs_direct_eq(Engine *,int enabled);
float bs_deess(Engine *engine);
float bs_compensation(Engine *engine);
float bs_response(int kind,double hz,double gain,double q,double frequency,double rate);
// Further controls: 10 sub bass %, 11 attack ±100, 12 de-esser %,
// 13 sibilance frequency in Hz, 14 Sony compensation on/off.
// Signature. 15 adaptive, 16 exciter, 17-19 low/mid/high compression,
// 20 spatial, 21 room mix, 22 room size, 23 warmth, 24 leveler,
// 25 voice (-100...100), 26 match, 27 impulse mix, 28-33 ear EQ (±6 dB).
void bs_reference(Engine *,int band,float dbRelative);
void bs_analyze(const float *stereo,int frames,double rate,float *bands);
float bs_before(Engine *,int);
float bs_stat(Engine *,int);
int bs_ir(Engine *,const float *stereo,int frames);
typedef struct Strip Strip;
Strip *bs_strip(void);
void bs_releaseStrip(Strip *);
void bs_stripSet(Strip *,int index,float db);
void bs_stripPrepare(Strip *,double rate);
void bs_add(Strip *,const float *source,float *mix,int frames);
float bs_stripPeak(Strip *);
