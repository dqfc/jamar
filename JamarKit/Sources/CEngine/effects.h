// The effects of a mixer track. All of them work in place on blocks of
// interleaved stereo, and get their memory when they are made.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace jamar {

constexpr float kPi = 3.14159265358979f;
inline float fromDb(float db) { return std::pow(10.0f, db * 0.05f); }

// One filter stage; the coefficients come from Robert Bristow-Johnson's cookbook.
struct Biquad {
    float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
    float z1[2] = {}, z2[2] = {};
    void norm(float B0, float B1, float B2, float A0, float A1, float A2) {
        b0 = B0 / A0; b1 = B1 / A0; b2 = B2 / A0; a1 = A1 / A0; a2 = A2 / A0;
    }
    void shelf(bool high, float freq, float db, float rate) {
        const float A = std::pow(10.0f, db / 40), w = 2 * kPi * freq / rate, c = std::cos(w);
        const float alpha = std::sin(w) / 2 * std::sqrt(2.0f), k = 2 * std::sqrt(A) * alpha, s = high ? -1.0f : 1.0f;
        norm(A * ((A + 1) - s * (A - 1) * c + k), s * 2 * A * ((A - 1) - s * (A + 1) * c), A * ((A + 1) - s * (A - 1) * c - k),
             (A + 1) + s * (A - 1) * c + k, s * -2 * ((A - 1) + s * (A + 1) * c), (A + 1) + s * (A - 1) * c - k);
    }
    void peak(float freq, float q, float db, float rate) {
        const float A = std::pow(10.0f, db / 40), w = 2 * kPi * freq / rate, c = std::cos(w), alpha = std::sin(w) / (2 * q);
        norm(1 + alpha * A, -2 * c, 1 - alpha * A, 1 + alpha / A, -2 * c, 1 - alpha / A);
    }
    float run(float x, int ch) {
        const float y = b0 * x + z1[ch];
        z1[ch] = b1 * x - a1 * y + z2[ch];
        z2[ch] = b2 * x - a2 * y;
        return y;
    }
    void clear() { z1[0] = z1[1] = z2[0] = z2[1] = 0; }
};

struct Eq {
    Biquad low, mid, high;
    float set[3] = {999, 999, 999};
    void process(float *x, int n, float l, float m, float h, float rate) {
        if (l != set[0]) low.shelf(false, 120, set[0] = l, rate);
        if (m != set[1]) mid.peak(1000, 0.7f, set[1] = m, rate);
        if (h != set[2]) high.shelf(true, 6500, set[2] = h, rate);
        for (int i = 0; i < n * 2; i++) x[i] = high.run(mid.run(low.run(x[i], i & 1), i & 1), i & 1);
    }
};

// A state-variable filter (after Andrew Simper), which stays calm while its knob is turned.
struct Filter {
    float s1[2] = {}, s2[2] = {}, cutoff = 0;
    void process(float *x, int n, int mode, float hz, float reso, float rate) {
        hz = std::clamp(hz, 20.0f, rate * 0.45f);
        if (cutoff <= 0) cutoff = hz;
        const float k = 2 - 1.92f * std::clamp(reso, 0.0f, 1.0f);
        const float step = std::pow(hz / cutoff, 1.0f / float(n));
        for (int i = 0; i < n; i += 8) {
            cutoff *= std::pow(step, float(std::min(8, n - i)));
            const float g = std::tan(kPi * cutoff / rate), a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2;
            for (int j = i; j < std::min(i + 8, n); j++)
                for (int c = 0; c < 2; c++) {
                    float &v = x[j * 2 + c];
                    const float v3 = v - s2[c], v1 = a1 * s1[c] + a2 * v3, v2 = s2[c] + a2 * s1[c] + a3 * v3;
                    s1[c] = 2 * v1 - s1[c];
                    s2[c] = 2 * v2 - s2[c];
                    v = mode == 0 ? v2 : mode == 1 ? v - k * v1 - v2 : k * v1;
                }
        }
        cutoff = hz;
    }
};

// Distortion, calculated at twice the rate to keep the harshest overtones out.
struct Drive {
    float last[2] = {}, tone[2] = {}, block[2] = {}, blockIn[2] = {};
    static float bend(float v) { return std::tanh(v + 0.12f) - 0.119427f; }
    void process(float *x, int n, float amount, float toneKnob, float mix, float rate) {
        const float gain = fromDb(amount * 42), level = 1 / std::pow(gain, 0.42f);
        const float g = 1 - std::exp(-2 * kPi * (600.0f * std::pow(30.0f, toneKnob)) / rate);
        for (int i = 0; i < n * 2; i++) {
            const int c = i & 1;
            const float in = x[i] * gain, half = 0.5f * (in + last[c]);
            last[c] = in;
            float y = 0.5f * (bend(half) + bend(in)) * level;
            tone[c] += g * (y - tone[c]);
            y = tone[c];
            block[c] = y - blockIn[c] + 0.9985f * block[c];       // removes the offset that the bend leaves
            blockIn[c] = y;
            x[i] += (block[c] - x[i]) * mix;
        }
    }
};

struct Compressor {
    float level = 0;
    void process(float *x, int n, float threshold, float ratio, float makeup, float rate) {
        const float attack = 1 - std::exp(-1 / (0.004f * rate)), release = 1 - std::exp(-1 / (0.12f * rate));
        const float limit = fromDb(threshold), slope = 1 / std::max(1.0f, ratio) - 1, out = fromDb(makeup);
        for (int i = 0; i < n; i++) {
            const float peak = std::max(std::fabs(x[i * 2]), std::fabs(x[i * 2 + 1]));
            level += (peak - level) * (peak > level ? attack : release);
            const float g = (level > limit ? std::pow(level / limit, slope) : 1.0f) * out;
            x[i * 2] *= g; x[i * 2 + 1] *= g;
        }
    }
};

// A delay line whose length is a power of two.
struct Line {
    std::vector<float> data;
    size_t mask = 0, at = 0;
    void make(size_t frames) {
        size_t n = 1;
        while (n < frames + 4) n <<= 1;
        data.assign(n, 0.0f); mask = n - 1;
    }
    void put(float v) { data[at & mask] = v; at++; }
    // 1 = the newest value.
    float get(float back) const {
        const size_t whole = size_t(back);
        const float f = back - float(whole);
        return data[(at - whole) & mask] * (1 - f) + data[(at - whole - 1) & mask] * f;
    }
    void clear() { std::fill(data.begin(), data.end(), 0.0f); }
};

struct Chorus {
    Line line[2];
    float phase = 0;
    void make(float rate) { for (auto &l : line) l.make(size_t(rate * 0.05f)); }
    void process(float *x, int n, float hz, float depth, float mix, float rate) {
        for (int i = 0; i < n; i++) {
            phase += hz / rate;
            if (phase >= 1) phase -= 1;
            for (int c = 0; c < 2; c++) {
                line[c].put(x[i * 2 + c]);
                const float a = std::sin(2 * kPi * (phase + 0.25f * c)), b = std::sin(2 * kPi * (phase * 1.0f + 0.5f + 0.25f * c));
                const float base = 0.013f * rate, reach = 0.0065f * depth * rate;
                const float wet = 0.5f * (line[c].get(base + reach * a) + line[c].get(base * 1.4f + reach * b));
                x[i * 2 + c] = x[i * 2 + c] * (1 - 0.35f * mix) + wet * mix * 0.9f;
            }
        }
    }
};

// Echoes in time with the song, which bounce between left and right.
struct Delay {
    Line line[2];
    float length = 0, damp[2] = {};
    float most = 0;
    void make(float rate) { most = rate * 2; for (auto &l : line) l.make(size_t(most)); }
    void process(float *x, int n, float frames, float feedback, float mix) {
        frames = std::clamp(frames, 32.0f, most - 2);
        if (length <= 0) length = frames;
        for (int i = 0; i < n; i++) {
            length += (frames - length) * 0.0004f;
            const float l = line[0].get(length), r = line[1].get(length);
            damp[0] += 0.45f * (l - damp[0]);
            damp[1] += 0.45f * (r - damp[1]);
            const float in = 0.5f * (x[i * 2] + x[i * 2 + 1]);
            line[0].put(in + damp[1] * feedback);
            line[1].put(damp[0] * std::max(feedback, 0.25f));
            x[i * 2] += l * mix;
            x[i * 2 + 1] += r * mix;
        }
    }
};

// Reverb: eight combs and four all-passes a side, the classic Schroeder-Moorer
// design with the tunings of Freeverb (by Jezar at Dreampoint, public domain).
struct Reverb {
    struct Ring { std::vector<float> data; size_t at = 0; float store = 0; };
    Ring comb[2][8], pass[2][4];
    void make(float rate) {
        static const int combs[8] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617}, passes[4] = {556, 441, 341, 225};
        for (int c = 0; c < 2; c++) {
            for (int i = 0; i < 8; i++) comb[c][i].data.assign(size_t((combs[i] + 23 * c) * rate / 44100), 0.0f);
            for (int i = 0; i < 4; i++) pass[c][i].data.assign(size_t((passes[i] + 23 * c) * rate / 44100), 0.0f);
        }
    }
    void process(float *x, int n, float size, float damp, float mix) {
        const float feedback = 0.7f + 0.28f * size, d = damp * 0.5f;
        for (int i = 0; i < n; i++) {
            const float in = (x[i * 2] + x[i * 2 + 1]) * 0.015f;
            for (int c = 0; c < 2; c++) {
                float sum = 0;
                for (auto &r : comb[c]) {
                    float &slot = r.data[r.at];
                    const float out = slot;
                    r.store = out * (1 - d) + r.store * d;
                    slot = in + r.store * feedback;
                    if (++r.at == r.data.size()) r.at = 0;
                    sum += out;
                }
                for (auto &r : pass[c]) {
                    float &slot = r.data[r.at];
                    const float out = slot;
                    slot = sum + out * 0.5f;
                    sum = out - sum;
                    if (++r.at == r.data.size()) r.at = 0;
                }
                x[i * 2 + c] = x[i * 2 + c] * (1 - 0.3f * mix) + sum * mix * 3;
            }
        }
    }
};

// Keeps the mix below the ceiling without distorting it: it looks a moment
// ahead, so the volume is already down when the peak arrives.
struct Limiter {
    static constexpr int kAhead = 64;
    float delay[kAhead * 2] = {}, wanted[kAhead], ramp[kAhead];
    double sum = kAhead;
    float held = 1;
    int at = 0;
    Limiter() { std::fill(wanted, wanted + kAhead, 1.0f); std::fill(ramp, ramp + kAhead, 1.0f); }
    void process(float *x, int n, float ceiling, float rate) {
        const float release = 1 - std::exp(-1 / (0.09f * rate));
        for (int i = 0; i < n; i++) {
            const float peak = std::max(std::fabs(x[i * 2]), std::fabs(x[i * 2 + 1]));
            wanted[at] = peak > ceiling ? ceiling / peak : 1.0f;
            float least = 1;
            if (wanted[at] < 1 || held < 1) least = *std::min_element(wanted, wanted + kAhead);
            held = std::min(least, held + (1 - held) * release);
            if (held > 0.99999f) held = 1;
            sum += held - ramp[at];
            ramp[at] = held;
            const float l = delay[at * 2], r = delay[at * 2 + 1];
            delay[at * 2] = x[i * 2]; delay[at * 2 + 1] = x[i * 2 + 1];
            if (++at == kAhead) at = 0;
            const float g = float(sum / kAhead);
            x[i * 2] = std::clamp(l * g, -ceiling, ceiling);
            x[i * 2 + 1] = std::clamp(r * g, -ceiling, ceiling);
        }
    }
};

} // namespace jamar
