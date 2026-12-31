#include "include/jamar_engine.h"
#include "effects.h"

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Weverything"
#endif
#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wall"
#endif
#define STB_VORBIS_NO_STDIO
#define STB_VORBIS_NO_PUSHDATA_API
#include "stb_vorbis.inc"
#undef L
#undef C
#undef R
#define TSF_IMPLEMENTATION
#define TSF_STATIC
#define TSF_NO_STDIO
#include "tsf.h"
#if defined(__clang__)
#pragma clang diagnostic pop
#endif
#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic pop
#endif

#include <atomic>
#include <memory>
#include <mutex>

#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

using namespace jamar;

namespace {
constexpr int kBlock = 256;             // the most frames calculated in one go
constexpr int kVoices = 64;             // for each track
constexpr int kMostTracks = 128;
constexpr int kMostHeld = 1024;         // notes of the song that sound at the same time
constexpr int kMostEvents = 1024;       // in one block
std::mutex g_fontLock;                  // the reference counts inside TinySoundFont are plain integers
}

// ---------------------------------------------------------------- shared ---

struct JFont {
    std::atomic<int> users{1};
    tsf *font = nullptr;
    void *map = nullptr;
    size_t size = 0;
};

static void dropFont(JFont *f)
{
    if (!f || f->users.fetch_sub(1) != 1) return;
    { std::lock_guard<std::mutex> hold(g_fontLock); tsf_close(f->font); }
    munmap(f->map, f->size);
    delete f;
}

struct JAudio {
    std::atomic<int> users{1};
    std::vector<float> data;            // interleaved stereo, with a silent frame at the end
    int64_t frames = 0;
    double rate = 48000;
};

static void dropAudio(JAudio *a) { if (a && a->users.fetch_sub(1) == 1) delete a; }

// ------------------------------------------------- handed to the audio thread

namespace {

// Something the audio thread uses and hands back once it has a newer one.
struct Handed {
    Handed *next = nullptr;
    virtual ~Handed() = default;
};

struct Sound : Handed {
    JFont *font = nullptr;
    tsf *player = nullptr;              // null for a track without an instrument
    int preset = 0;
    ~Sound() override {
        { std::lock_guard<std::mutex> hold(g_fontLock); tsf_close(player); }
        dropFont(font);
    }
};

struct SongData : Handed {
    std::vector<JNote> notes;           // sorted by start
    std::vector<JClip> clips;
    double tempo = 120, end = 0;
    int beatsPerBar = 4;
    ~SongData() override { for (auto &c : clips) dropAudio(c.audio); }
};

struct Command {
    enum Kind : int { Play, Stop, Seek, On, Off, AllOff, Bend } kind;
    int track, key, velocity;
    double a, b;
};

// One thread writes, another reads, nobody waits.
struct Queue {
    static constexpr unsigned kSize = 1024;
    Command items[kSize];
    std::atomic<unsigned> head{0}, tail{0};
    bool push(const Command &c) {
        const unsigned h = head.load(std::memory_order_relaxed);
        if (h - tail.load(std::memory_order_acquire) >= kSize) return false;
        items[h % kSize] = c;
        head.store(h + 1, std::memory_order_release);
        return true;
    }
    bool pop(Command &c) {
        const unsigned t = tail.load(std::memory_order_relaxed);
        if (t == head.load(std::memory_order_acquire)) return false;
        c = items[t % kSize];
        tail.store(t + 1, std::memory_order_release);
        return true;
    }
};

constexpr int kFxCount = int(sizeof(JEffects) / sizeof(float));
static_assert(sizeof(JEffects) == kFxCount * sizeof(float), "only floats");

struct Track {
    // written by the control thread
    std::atomic<Sound *> newSound{nullptr};
    std::atomic<float> volume{1}, pan{0}, mute{0};
    std::atomic<float> fx[kFxCount];
    // written by the audio thread
    std::atomic<float> meter[2];
    // only for the audio thread
    Sound *sound = nullptr;
    float gain[2] = {0, 0};
    int quiet = 0;                      // frames since it last made a sound
    bool audible = false;               // something plays in this block
    Eq eq; Filter filter; Drive drive; Compressor comp; Chorus chorus; Delay delay; Reverb reverb;
    Track() {
        for (auto &f : fx) f.store(0, std::memory_order_relaxed);
        meter[0].store(0); meter[1].store(0);
    }
};

struct Held { int track, key; double end; };
struct Event { int frame, order, track, key, velocity; };

} // namespace

struct JEngine {
    double rate;
    int trackCount;
    std::unique_ptr<Track[]> tracks;

    Queue queue;
    std::atomic<SongData *> newSong{nullptr};
    std::atomic<Handed *> finished{nullptr};
    std::atomic<float> master{1}, metronome{0};
    std::atomic<float> meter[2];
    std::atomic<double> loopStart{0}, loopEnd{0}, position{0};
    std::atomic<bool> loopOn{false}, playing{false};
    std::atomic<int> voices{0};

    // only for the audio thread
    SongData *song = nullptr;
    bool running = false;
    double beat = 0, songFrom = 0;      // the song is silent before songFrom (count-in)
    size_t nextNote = 0;
    Held held[kMostHeld];
    int heldCount = 0;
    Event events[kMostEvents];
    int eventCount = 0;
    float clickPhase = 0, clickLevel = 0, clickPitch = 1000, masterGain = 1;
    Limiter limiter;
    alignas(16) float mix[kBlock * 2], work[kBlock * 2];

    void giveBack(Handed *h) {
        if (!h) return;
        Handed *top = finished.load(std::memory_order_relaxed);
        do h->next = top; while (!finished.compare_exchange_weak(top, h, std::memory_order_release, std::memory_order_relaxed));
    }

    void addEvent(int frame, int order, int track, int key, int velocity) {
        if (eventCount < kMostEvents && track >= 0 && track < trackCount) events[eventCount++] = {frame, order, track, key, velocity};
    }

    void findNextNote() {
        nextNote = song ? size_t(std::lower_bound(song->notes.begin(), song->notes.end(), beat - 1e-9,
                                                   [](const JNote &n, double b) { return n.start < b; }) - song->notes.begin()) : 0;
    }

    void releaseHeld(int frame) {
        for (int i = 0; i < heldCount; i++) addEvent(frame, 0, held[i].track, held[i].key, 0);
        heldCount = 0;
    }

    void takeNew() {
        if (SongData *s = newSong.exchange(nullptr, std::memory_order_acquire)) {
            // Notes that sound now keep their end from the old song. What starts later comes from the new one.
            giveBack(song);
            song = s;
            findNextNote();
        }
        for (int t = 0; t < trackCount; t++)
            if (Sound *s = tracks[t].newSound.exchange(nullptr, std::memory_order_acquire)) {
                giveBack(tracks[t].sound);
                tracks[t].sound = s;
            }
    }

    void commands() {
        Command c;
        while (queue.pop(c)) {
            switch (c.kind) {
            case Command::Play:
                releaseHeld(0);
                songFrom = c.a; beat = c.a - c.b; running = true;
                findNextNote();
                if (c.b > 0) while (song && nextNote < song->notes.size() && song->notes[nextNote].start < songFrom - 1e-9) nextNote++;
                break;
            case Command::Stop: releaseHeld(0); running = false; clickLevel = 0; break;
            case Command::Seek: releaseHeld(0); songFrom = beat = c.a; findNextNote(); break;
            case Command::On: addEvent(0, 1, c.track, c.key, c.velocity); break;
            case Command::Off: addEvent(0, 0, c.track, c.key, 0); break;
            case Command::AllOff:
                heldCount = 0;
                for (int t = 0; t < trackCount; t++) if (tracks[t].sound && tracks[t].sound->player) tsf_note_off_all(tracks[t].sound->player);
                break;
            case Command::Bend:
                if (Sound *s = tracks[c.track].sound; s && s->player) tsf_channel_set_pitchwheel(s->player, 0, int(8192 + std::clamp(c.a, -12.0, 12.0) / 12 * 8191));
                break;
            }
        }
    }

    void playClip(const JClip &c, float *out, int frames, double from, double beatsPerFrame) {
        // Where the block is inside the recording.
        const double step = c.audio->rate / rate, secondsPerBeat = 60 / song->tempo;
        double at = ((from - c.start) * secondsPerBeat + c.offset) * c.audio->rate;
        const float *data = c.audio->data.data();
        for (int i = 0; i < frames; i++, at += step) {
            const double b = from + i * beatsPerFrame;
            if (b < c.start || b >= c.start + c.length || at < 0 || at >= double(c.audio->frames)) continue;
            // A few milliseconds of fade hide the clicks at the cuts.
            const double edge = std::min(b - c.start, c.start + c.length - b) * secondsPerBeat;
            const float g = c.gain * float(std::min(1.0, edge / 0.004));
            const size_t k = size_t(at);
            const float f = float(at - double(k));
            out[i * 2] += (data[k * 2] + (data[k * 2 + 2] - data[k * 2]) * f) * g;
            out[i * 2 + 1] += (data[k * 2 + 1] + (data[k * 2 + 3] - data[k * 2 + 1]) * f) * g;
        }
    }

    void playTrack(int index, int frames, double from, double beatsPerFrame) {
        Track &t = tracks[index];
        std::memset(work, 0, sizeof(float) * size_t(frames) * 2);
        bool sounds = false;
        if (Sound *s = t.sound; s && s->player) {
            int done = 0;
            for (int i = 0; i < eventCount; i++) {
                const Event &e = events[i];
                if (e.track != index) continue;
                if (e.frame > done) { tsf_render_float(s->player, work + done * 2, e.frame - done, 1); done = e.frame; }
                if (e.order) tsf_channel_note_on(s->player, 0, e.key, float(e.velocity) / 127.0f);
                else tsf_channel_note_off(s->player, 0, e.key);
                sounds = true;
            }
            if (done < frames) tsf_render_float(s->player, work + done * 2, frames - done, 1);
            const int v = tsf_active_voice_count(s->player);
            voicesNow += v;
            sounds |= v > 0;
        }
        if (running && song && from + frames * beatsPerFrame > songFrom)
            for (const JClip &c : song->clips)
                if (c.track == index && c.start < from + frames * beatsPerFrame && c.start + c.length > from) {
                    playClip(c, work, frames, from, beatsPerFrame);
                    sounds = true;
                }
        // Echoes and reverb ring on; after that a silent track costs nothing.
        t.quiet = sounds ? 0 : std::min(t.quiet + frames, 1 << 28);
        if (t.quiet > rate * 12) { t.gain[0] = t.gain[1] = 0; return; }

        JEffects f;
        float *raw = reinterpret_cast<float *>(&f);
        for (int i = 0; i < kFxCount; i++) raw[i] = t.fx[i].load(std::memory_order_relaxed);
        const float r = float(rate);
        if (f.eqOn > 0) t.eq.process(work, frames, f.eqLow, f.eqMid, f.eqHigh, r);
        if (f.filterOn > 0) t.filter.process(work, frames, int(f.filterMode), f.filterCutoff, f.filterResonance, r);
        if (f.driveOn > 0) t.drive.process(work, frames, f.driveAmount, f.driveTone, f.driveMix, r);
        if (f.compOn > 0) t.comp.process(work, frames, f.compThreshold, f.compRatio, f.compGain, r);
        if (f.chorusOn > 0) t.chorus.process(work, frames, f.chorusRate, f.chorusDepth, f.chorusMix, r);
        if (f.delayOn > 0) t.delay.process(work, frames, f.delayBeats * 60 / float(song ? song->tempo : 120) * r, f.delayFeedback, f.delayMix);
        if (f.reverbOn > 0) t.reverb.process(work, frames, f.reverbSize, f.reverbDamp, f.reverbMix);

        const float volume = t.mute.load(std::memory_order_relaxed) > 0 ? 0 : t.volume.load(std::memory_order_relaxed);
        const float pan = t.pan.load(std::memory_order_relaxed);
        const float goal[2] = {volume * std::min(1.0f, 1 - pan), volume * std::min(1.0f, 1 + pan)};
        float peak[2] = {};
        for (int c = 0; c < 2; c++) {
            const float step = (goal[c] - t.gain[c]) / float(frames);
            float g = t.gain[c];
            for (int i = 0; i < frames; i++) {
                g += step;
                const float v = work[i * 2 + c] * g;
                mix[i * 2 + c] += v;
                peak[c] = std::max(peak[c], std::fabs(v));
            }
            t.gain[c] = goal[c];
            if (peak[c] > t.meter[c].load(std::memory_order_relaxed)) t.meter[c].store(peak[c], std::memory_order_relaxed);
        }
    }

    void click(int frames, double from, double beatsPerFrame) {
        const bool counting = from < songFrom - 1e-9;
        if (!running || (!counting && metronome.load(std::memory_order_relaxed) <= 0)) { clickLevel = 0; return; }
        const int bar = song ? song->beatsPerBar : 4;
        const double to = from + frames * beatsPerFrame, tick = std::ceil(from - 1e-9);
        const int start = tick < to ? std::clamp(int((tick - from) / beatsPerFrame), 0, frames - 1) : -1;
        for (int i = 0; i < frames; i++) {
            if (i == start) {
                const long n = long(tick);
                clickPitch = ((n % bar) + bar) % bar == 0 ? 1760 : 1320;
                clickLevel = 0.35f; clickPhase = 0;
            }
            if (clickLevel < 1e-4f) continue;
            const float v = std::sin(clickPhase) * clickLevel;
            clickPhase += 2 * kPi * clickPitch / float(rate);
            clickLevel *= std::exp(-1 / (0.012f * float(rate)));
            mix[i * 2] += v; mix[i * 2 + 1] += v;
        }
    }

    int voicesNow = 0;

    // Calculates up to so many frames; fewer if the song jumps or ends.
    int block(int frames) {
        eventCount = 0;
        takeNew();
        commands();
        const double beatsPerFrame = (song ? song->tempo : 120) / 60 / rate;
        const double from = beat;
        bool jump = false, stop = false;
        double jumpTo = 0;
        if (running) {
            const double ls = loopStart.load(std::memory_order_relaxed), le = loopEnd.load(std::memory_order_relaxed);
            double limit = 0;
            if (loopOn.load(std::memory_order_relaxed) && le > ls + 1e-3 && beat < le - 1e-9) { limit = le; jump = true; jumpTo = ls; }
            else if (song && song->end > 0) { limit = song->end; stop = true; }
            if (jump || stop) {
                const double left = std::max(0.0, std::ceil((limit - beat) / beatsPerFrame - 1e-6));
                if (left > frames) jump = stop = false;
                else frames = std::max(1, int(left));
            }
            const double to = from + frames * beatsPerFrame;
            for (int i = 0; i < heldCount;) {
                if (held[i].end < to) {
                    addEvent(std::clamp(int((held[i].end - from) / beatsPerFrame), 0, frames - 1), 0, held[i].track, held[i].key, 0);
                    held[i] = held[--heldCount];
                } else i++;
            }
            if (song)
                for (; nextNote < song->notes.size() && song->notes[nextNote].start < to - 1e-9; nextNote++) {
                    const JNote &n = song->notes[nextNote];
                    if (n.start < songFrom - 1e-9) continue;
                    const int at = std::clamp(int((n.start - from) / beatsPerFrame), 0, frames - 1);
                    // The same key again: let go of it first.
                    for (int i = 0; i < heldCount; i++)
                        if (held[i].track == n.track && held[i].key == n.key) {
                            addEvent(at, 0, n.track, n.key, 0);
                            held[i] = held[--heldCount];
                            break;
                        }
                    if (heldCount >= kMostHeld) continue;
                    addEvent(at, 1, n.track, n.key, n.velocity);
                    const double end = n.start + std::max(n.length, 0.01);
                    if (end < to) addEvent(std::clamp(int((end - from) / beatsPerFrame), at, frames - 1), 2, n.track, n.key, 0);
                    else held[heldCount++] = {n.track, n.key, end};
                }
            if (jump || stop) releaseHeld(frames - 1);
        }
        // By time; at the same time first off, then on, then the end of very short notes.
        std::sort(events, events + eventCount, [](const Event &a, const Event &b) {
            return a.frame != b.frame ? a.frame < b.frame : a.order < b.order;
        });
        for (int i = 0; i < eventCount; i++) if (events[i].order == 2) events[i].order = 0;

        std::memset(mix, 0, sizeof(float) * size_t(frames) * 2);
        voicesNow = 0;
        for (int t = 0; t < trackCount; t++) playTrack(t, frames, from, beatsPerFrame);
        const float goal = master.load(std::memory_order_relaxed), step = (goal - masterGain) / float(frames);
        for (int i = 0; i < frames; i++) { masterGain += step; mix[i * 2] *= masterGain; mix[i * 2 + 1] *= masterGain; }
        click(frames, from, beatsPerFrame);
        limiter.process(mix, frames, 0.97f, float(rate));

        if (running) {
            beat = jump ? jumpTo : from + frames * beatsPerFrame;
            if (jump) { songFrom = std::min(songFrom, jumpTo); findNextNote(); }
            if (stop) running = false;
        }
        position.store(beat, std::memory_order_relaxed);
        playing.store(running, std::memory_order_release);
        voices.store(voicesNow, std::memory_order_relaxed);
        return frames;
    }
};

// ------------------------------------------------------------------ fonts ---

JFont *je_font_open(const char *path)
{
    const int fd = open(path, O_RDONLY);
    if (fd < 0) return nullptr;
    struct stat info;
    void *map = MAP_FAILED;
    if (fstat(fd, &info) == 0 && info.st_size > 64 && info.st_size < 0x7fffffff)
        map = mmap(nullptr, size_t(info.st_size), PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (map == MAP_FAILED) return nullptr;
    tsf *f = tsf_load_memory(map, int(info.st_size));
    if (!f || tsf_get_presetcount(f) < 1) {
        if (f) tsf_close(f);
        munmap(map, size_t(info.st_size));
        return nullptr;
    }
    auto *font = new JFont;
    font->font = f; font->map = map; font->size = size_t(info.st_size);
    return font;
}

void je_font_close(JFont *font) { dropFont(font); }
int je_font_preset_count(const JFont *f) { return tsf_get_presetcount(f->font); }
const char *je_font_preset_name(const JFont *f, int i) { const char *n = tsf_get_presetname(f->font, i); return n ? n : ""; }
int je_font_preset_bank(const JFont *f, int i) { return i >= 0 && i < f->font->presetNum ? f->font->presets[i].bank : 0; }
int je_font_preset_number(const JFont *f, int i) { return i >= 0 && i < f->font->presetNum ? f->font->presets[i].preset : 0; }
int je_font_find(const JFont *f, int bank, int number) { return tsf_get_presetindex(f->font, bank, number); }

void je_font_preset_range(const JFont *f, int i, int *low, int *high)
{
    *low = 127; *high = 0;
    if (i < 0 || i >= f->font->presetNum) return;
    const tsf_preset &p = f->font->presets[i];
    for (int r = 0; r < p.regionNum; r++) {
        *low = std::min(*low, int(p.regions[r].lokey));
        *high = std::max(*high, int(p.regions[r].hikey));
    }
}

// Reads the samples of a preset into memory now, not when its first note plays.
static void warmUp(const JFont *font, int preset)
{
    const tsf *f = font->font;
    if (f->ownedSamples || preset < 0 || preset >= f->presetNum) return;
    const long page = sysconf(_SC_PAGESIZE);
    size_t budget = 96u << 20;
    unsigned sum = 0;
    for (int i = 0; i < f->presets[preset].regionNum; i++) {
        const tsf_region &r = f->presets[preset].regions[i];
        if (r.end <= r.offset) continue;
        const size_t bytes = (r.end - r.offset) * sizeof(short);
        if (bytes > budget) break;
        budget -= bytes;
        const volatile char *at = reinterpret_cast<const volatile char *>(f->fontSamples + r.offset);
        for (size_t b = 0; b < bytes; b += size_t(page)) sum += unsigned(at[b]);
    }
    (void)sum;
}

// ------------------------------------------------------------------ audio ---

JAudio *je_audio_create(const float *left, const float *right, int64_t frames, double rate)
{
    if (frames < 1 || rate <= 0) return nullptr;
    auto *a = new JAudio;
    a->frames = frames; a->rate = rate;
    a->data.assign(size_t(frames + 2) * 2, 0.0f);
    for (int64_t i = 0; i < frames; i++) {
        a->data[size_t(i) * 2] = left[i];
        a->data[size_t(i) * 2 + 1] = right ? right[i] : left[i];
    }
    return a;
}

void je_audio_release(JAudio *a) { dropAudio(a); }

// ----------------------------------------------------------------- engine ---

JEngine *je_create(double rate, int tracks)
{
    auto *e = new JEngine;
    e->rate = rate;
    e->trackCount = std::clamp(tracks, 1, kMostTracks);
    e->tracks.reset(new Track[size_t(e->trackCount)]);
    for (int t = 0; t < e->trackCount; t++) {
        e->tracks[t].chorus.make(float(rate));
        e->tracks[t].delay.make(float(rate));
        e->tracks[t].reverb.make(float(rate));
    }
    e->meter[0].store(0); e->meter[1].store(0);
    return e;
}

void je_collect(JEngine *e)
{
    Handed *h = e->finished.exchange(nullptr, std::memory_order_acquire);
    while (h) { Handed *next = h->next; delete h; h = next; }
}

void je_destroy(JEngine *e)
{
    if (!e) return;
    je_collect(e);
    delete e->song;
    delete e->newSong.load();
    for (int t = 0; t < e->trackCount; t++) { delete e->tracks[t].sound; delete e->tracks[t].newSound.load(); }
    delete e;
}

void je_render(JEngine *e, float *left, float *right, int frames)
{
    for (int done = 0; done < frames;) {
        const int n = e->block(std::min(kBlock, frames - done));
        float peak[2] = {};
        for (int i = 0; i < n; i++) {
            const float l = e->mix[i * 2], r = e->mix[i * 2 + 1];
            left[done + i] = l; right[done + i] = r;
            peak[0] = std::max(peak[0], std::fabs(l)); peak[1] = std::max(peak[1], std::fabs(r));
        }
        for (int c = 0; c < 2; c++)
            if (peak[c] > e->meter[c].load(std::memory_order_relaxed)) e->meter[c].store(peak[c], std::memory_order_relaxed);
        done += n;
    }
}

void je_set_instrument(JEngine *e, int track, JFont *font, int preset)
{
    if (track < 0 || track >= e->trackCount) return;
    auto *s = new Sound;
    if (font) {
        std::lock_guard<std::mutex> hold(g_fontLock);
        s->font = font; font->users.fetch_add(1);
        s->player = tsf_copy(font->font);
    }
    if (s->player) {
        s->preset = preset;
        tsf_set_output(s->player, TSF_STEREO_INTERLEAVED, int(e->rate), 0);
        tsf_set_max_voices(s->player, kVoices);
        tsf_channel_set_presetindex(s->player, 0, std::clamp(preset, 0, font->font->presetNum - 1));
        tsf_channel_set_pitchrange(s->player, 0, 12);
        warmUp(font, preset);
    }
    delete e->tracks[track].newSound.exchange(s, std::memory_order_acq_rel);
}

void je_set_mix(JEngine *e, int track, JMix m)
{
    if (track < 0 || track >= e->trackCount) return;
    Track &t = e->tracks[track];
    t.volume.store(m.volume, std::memory_order_relaxed);
    t.pan.store(std::clamp(m.pan, -1.0f, 1.0f), std::memory_order_relaxed);
    t.mute.store(m.mute ? 1.0f : 0.0f, std::memory_order_relaxed);
}

void je_set_effects(JEngine *e, int track, const JEffects *fx)
{
    if (track < 0 || track >= e->trackCount) return;
    const float *raw = reinterpret_cast<const float *>(fx);
    for (int i = 0; i < kFxCount; i++) e->tracks[track].fx[i].store(raw[i], std::memory_order_relaxed);
}

void je_set_master(JEngine *e, float volume) { e->master.store(volume, std::memory_order_relaxed); }

void je_set_song(JEngine *e, const JSong *s)
{
    auto *d = new SongData;
    if (s->notes) d->notes.assign(s->notes, s->notes + s->noteCount);
    std::stable_sort(d->notes.begin(), d->notes.end(), [](const JNote &a, const JNote &b) { return a.start < b.start; });
    if (s->clips) d->clips.assign(s->clips, s->clips + s->clipCount);
    for (auto &c : d->clips) c.audio->users.fetch_add(1);
    d->tempo = std::clamp(s->tempo, 10.0, 999.0);
    d->beatsPerBar = std::max(1, int(s->beatsPerBar));
    d->end = s->end;
    delete e->newSong.exchange(d, std::memory_order_acq_rel);
}

void je_set_loop(JEngine *e, bool on, double start, double end)
{
    e->loopOn.store(false); e->loopStart.store(start); e->loopEnd.store(end); e->loopOn.store(on);
}

void je_set_metronome(JEngine *e, bool on) { e->metronome.store(on ? 1.0f : 0.0f); }
void je_play(JEngine *e, double beat, double countIn) { e->queue.push({Command::Play, 0, 0, 0, beat, std::max(0.0, countIn)}); }
void je_stop(JEngine *e) { e->queue.push({Command::Stop, 0, 0, 0, 0, 0}); }
void je_seek(JEngine *e, double beat) { e->position.store(beat); e->queue.push({Command::Seek, 0, 0, 0, beat, 0}); }
bool je_is_playing(const JEngine *e) { return e->playing.load(std::memory_order_acquire); }
double je_position(const JEngine *e) { return e->position.load(std::memory_order_relaxed); }
void je_note_on(JEngine *e, int t, int key, int v) { if (t >= 0 && t < e->trackCount) e->queue.push({Command::On, t, std::clamp(key, 0, 127), std::clamp(v, 1, 127), 0, 0}); }
void je_note_off(JEngine *e, int t, int key) { if (t >= 0 && t < e->trackCount) e->queue.push({Command::Off, t, std::clamp(key, 0, 127), 0, 0, 0}); }
void je_all_notes_off(JEngine *e) { e->queue.push({Command::AllOff, 0, 0, 0, 0, 0}); }
void je_bend(JEngine *e, int t, float s) { if (t >= 0 && t < e->trackCount) e->queue.push({Command::Bend, t, 0, 0, s, 0}); }
int je_voice_count(const JEngine *e) { return e->voices.load(std::memory_order_relaxed); }

void je_meter(JEngine *e, int track, float *left, float *right)
{
    auto *m = track < 0 ? e->meter : e->tracks[std::min(track, e->trackCount - 1)].meter;
    *left = m[0].exchange(0, std::memory_order_relaxed);
    *right = m[1].exchange(0, std::memory_order_relaxed);
}
