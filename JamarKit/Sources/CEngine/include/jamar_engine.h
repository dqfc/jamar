// Jamar's sound engine: SoundFont instruments, audio clips, effects, a mixer
// and a sequencer. Plain C, so that Swift can call it.
//
// Threads: je_render() runs on the audio thread and never locks, allocates or
// frees. Everything else is called from one other thread at a time ("the
// control thread", in the app the main thread). Whatever the audio thread has
// finished with is handed back and freed by je_collect().
#pragma once
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct JEngine JEngine;
typedef struct JFont JFont;
typedef struct JAudio JAudio;

// --- SoundFonts (.sf2, .sf3) ---
// The samples stay in the file and are paged in as needed, so big fonts are fine.
JFont *_Nullable je_font_open(const char *_Nonnull path);
void je_font_close(JFont *_Nullable font);               // safe while engines still use it
int je_font_preset_count(const JFont *_Nonnull font);
const char *_Nonnull je_font_preset_name(const JFont *_Nonnull font, int index);
int je_font_preset_bank(const JFont *_Nonnull font, int index);
int je_font_preset_number(const JFont *_Nonnull font, int index);
int je_font_find(const JFont *_Nonnull font, int bank, int number);   // -1 if missing
// The lowest and highest key that make a sound.
void je_font_preset_range(const JFont *_Nonnull font, int index, int *_Nonnull low, int *_Nonnull high);

// --- recorded audio ---
// Copies the sound. right may be null for one channel.
JAudio *_Nullable je_audio_create(const float *_Nonnull left, const float *_Nullable right, int64_t frames, double rate);
void je_audio_release(JAudio *_Nullable audio);          // safe while engines still use it

// --- what a track sounds like ---
typedef struct {
    float volume;                                        // 0..1.5, 1 = as recorded
    float pan;                                           // -1..1
    bool mute;                                           // also set when another track is on solo
} JMix;

typedef struct {
    float eqOn, eqLow, eqMid, eqHigh;                    // dB
    float filterOn, filterMode, filterCutoff, filterResonance;   // 0 low-pass, 1 high-pass, 2 band-pass; Hz; 0..1
    float driveOn, driveAmount, driveTone, driveMix;     // 0..1
    float compOn, compThreshold, compRatio, compGain;    // dB, n:1, dB
    float chorusOn, chorusRate, chorusDepth, chorusMix;  // Hz, 0..1
    float delayOn, delayBeats, delayFeedback, delayMix;
    float reverbOn, reverbSize, reverbDamp, reverbMix;
} JEffects;

// --- the song ---
typedef struct {
    double start, length;                                // in beats
    int32_t track;
    int16_t key, velocity;                               // 0..127
} JNote;

typedef struct {
    double start, length;                                // in beats
    double offset;                                       // seconds into the recording
    int32_t track;
    float gain;
    JAudio *_Nonnull audio;
} JClip;

typedef struct {
    const JNote *_Nullable notes;
    int32_t noteCount;
    const JClip *_Nullable clips;
    int32_t clipCount;
    double tempo;                                        // beats per minute
    int32_t beatsPerBar;
    double end;                                          // plays until here, then stops by itself; 0 = never
} JSong;

// --- the engine ---
JEngine *_Nonnull je_create(double sampleRate, int tracks);
void je_destroy(JEngine *_Nullable e);                   // the audio thread must have stopped
void je_render(JEngine *_Nonnull e, float *_Nonnull left, float *_Nonnull right, int frames);
void je_collect(JEngine *_Nonnull e);                    // call now and then

void je_set_instrument(JEngine *_Nonnull e, int track, JFont *_Nullable font, int preset);
void je_set_mix(JEngine *_Nonnull e, int track, JMix mix);
void je_set_effects(JEngine *_Nonnull e, int track, const JEffects *_Nonnull fx);
void je_set_master(JEngine *_Nonnull e, float volume);
void je_set_song(JEngine *_Nonnull e, const JSong *_Nonnull song);   // copies; fine while playing
void je_set_loop(JEngine *_Nonnull e, bool on, double start, double end);
void je_set_metronome(JEngine *_Nonnull e, bool on);

// countIn: beats of metronome before the song starts.
void je_play(JEngine *_Nonnull e, double beat, double countIn);
void je_stop(JEngine *_Nonnull e);
void je_seek(JEngine *_Nonnull e, double beat);
bool je_is_playing(const JEngine *_Nonnull e);
double je_position(const JEngine *_Nonnull e);           // in beats; below the start while counting in

void je_note_on(JEngine *_Nonnull e, int track, int key, int velocity);
void je_note_off(JEngine *_Nonnull e, int track, int key);
void je_all_notes_off(JEngine *_Nonnull e);
void je_bend(JEngine *_Nonnull e, int track, float semitones);        // -12..12

// The loudest sample since the last call. track -1 is the master.
void je_meter(JEngine *_Nonnull e, int track, float *_Nonnull left, float *_Nonnull right);
int je_voice_count(const JEngine *_Nonnull e);

#ifdef __cplusplus
}
#endif
