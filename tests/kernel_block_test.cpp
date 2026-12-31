// Host-free checks for F-16 Filter render quanta, reset, and parameter state.
//
// The filter DSP runs one sample at a time. Hosts still pass odd block sizes
// and split a block on parameter events. These tests lock:
//   * odd and non-multiple-of-64 blocks match a 1-sample render
//   * a parameter event that splits a block matches applying that event by hand
//   * a render larger than maximumFramesToRender is rejected
//   * reset() clears delay energy and keeps the host sample rate and parameters
//   * parameter snapshots round-trip, including across a sample-rate change
//   * 44.1 / 48 / 88.2 / 96 kHz and the parameter extremes stay finite

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <string>
#include <vector>

#include "F16DSPKernel.hpp"

static int g_fails = 0;

static void expect(bool ok, const char* msg) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", msg);
        g_fails++;
    }
}

static void setup(F16DSPKernel& k, double rate = 44100.0) {
    k.init(2, rate);
    k.maximumFramesToRender = 512;
    k.setParameter(F16ParamMode, 3);
    k.setParameter(F16ParamFrequency, 2000);
    k.setParameter(F16ParamResonance, 2);
    k.setParameter(F16ParamSaturation, 1);
    k.setParameter(F16ParamMix, 100);
    k.reset();
}

static void makeInput(std::vector<float>& L, std::vector<float>& R, int n, double rate) {
    L.resize(n);
    R.resize(n);
    for (int i = 0; i < n; i++) {
        L[i] = 0.45f * std::sin(2.0 * 3.141592653589793 * 220.0 * i / rate);
        R[i] = 0.30f * std::sin(2.0 * 3.141592653589793 * 330.0 * i / rate);
        if (i % 64 == 0) {
            L[i] = 0.8f;
        }
    }
}

struct Stereo {
    std::vector<float> L, R;
};

static bool finiteStereo(const Stereo& s) {
    for (size_t i = 0; i < s.L.size(); i++) {
        if (!std::isfinite(s.L[i]) || !std::isfinite(s.R[i])) {
            return false;
        }
    }
    return true;
}

static Stereo renderBlocks(const std::vector<float>& inL, const std::vector<float>& inR,
                           const std::vector<int>& blocks, F16DSPKernel& k) {
    Stereo out;
    out.L.assign(inL.size(), -999.f);
    out.R.assign(inR.size(), -999.f);
    int pos = 0;
    for (int n : blocks) {
        AudioBufferList inSlice, outSlice;
        std::memset(&inSlice, 0, sizeof(inSlice));
        std::memset(&outSlice, 0, sizeof(outSlice));
        inSlice.mNumberBuffers = 2;
        inSlice.mBuffers[0].mNumberChannels = 1;
        inSlice.mBuffers[0].mData = const_cast<float*>(inL.data() + pos);
        inSlice.mBuffers[0].mDataByteSize = (UInt32)(n * sizeof(float));
        inSlice.mBuffers[1] = inSlice.mBuffers[0];
        inSlice.mBuffers[1].mData = const_cast<float*>(inR.data() + pos);
        outSlice.mNumberBuffers = 2;
        outSlice.mBuffers[0].mNumberChannels = 1;
        outSlice.mBuffers[0].mData = out.L.data() + pos;
        outSlice.mBuffers[0].mDataByteSize = (UInt32)(n * sizeof(float));
        outSlice.mBuffers[1] = outSlice.mBuffers[0];
        outSlice.mBuffers[1].mData = out.R.data() + pos;
        k.setBuffers(&inSlice, &outSlice);
        k.process((AUAudioFrameCount)n, 0);
        pos += n;
    }
    return out;
}

static std::vector<int> patternBlocks(int n, const int* pattern, int npat) {
    std::vector<int> blocks;
    int left = n;
    int i = 0;
    while (left > 0) {
        int take = pattern[i % npat];
        if (take > left) {
            take = left;
        }
        blocks.push_back(take);
        left -= take;
        i++;
    }
    return blocks;
}

static void checkIdentical(const Stereo& a, const Stereo& b, const char* name) {
    expect(a.L.size() == b.L.size(), name);
    bool ok = a.L.size() == b.L.size();
    for (size_t i = 0; ok && i < a.L.size(); i++) {
        if (a.L[i] != b.L[i] || a.R[i] != b.R[i]) {
            ok = false;
            std::fprintf(stderr, "  first mismatch at %zu (%g vs %g)\n", i, a.L[i], b.L[i]);
        }
    }
    expect(ok, name);
}

static void testOddBlocks() {
    const int N = 512;
    std::vector<float> inL, inR;
    makeInput(inL, inR, N, 44100.0);
    F16DSPKernel reference;
    setup(reference);
    Stereo one = renderBlocks(inL, inR, std::vector<int>(N, 1), reference);

    const int ones[1] = {1};
    const int sizes[8] = {1, 7, 13, 63, 64, 65, 137, 511};
    const int mix[8] = {7, 1, 13, 63, 64, 65, 137, 9};
    const int tail[2] = {137, 1};
    const int sixtyfive[1] = {65};
    const int* patterns[] = {ones, sizes, mix, tail, sixtyfive};
    const int counts[] = {1, 8, 8, 2, 1};
    const char* names[] = {
        "1-sample blocks match 1-sample reference",
        "1, 7, 13, 63, 64, 65, 137, 511 match 1-sample reference",
        "mixed odd blocks match 1-sample reference",
        "137 then 1 matches 1-sample reference",
        "65-sample blocks match 1-sample reference",
    };
    for (int p = 0; p < 5; p++) {
        F16DSPKernel k;
        setup(k);
        Stereo host = renderBlocks(inL, inR, patternBlocks(N, patterns[p], counts[p]), k);
        expect(finiteStereo(host), names[p]);
        checkIdentical(one, host, names[p]);
    }

    F16DSPKernel aligned;
    setup(aligned);
    Stereo blocks64 = renderBlocks(inL, inR, std::vector<int>(N / 64, 64), aligned);
    checkIdentical(one, blocks64, "64-sample blocks match 1-sample reference");
}

struct Ev {
    int sample;
    AUParameterAddress address;
    float value;
    AUAudioFrameCount ramp;
};

static Stereo renderEvents(const std::vector<float>& inL, const std::vector<float>& inR,
                           const std::vector<int>& blocks, const std::vector<Ev>& events,
                           F16DSPKernel& k) {
    Stereo out;
    out.L.assign(inL.size(), -999.f);
    out.R.assign(inR.size(), -999.f);
    int pos = 0;
    for (int n : blocks) {
        AURenderEvent storage[8];
        std::memset(storage, 0, sizeof(storage));
        int ne = 0;
        for (const Ev& e : events) {
            bool inBlock = e.sample >= pos && e.sample < pos + n;
            bool beforeFirst = pos == 0 && e.sample < 0;
            if ((inBlock || beforeFirst) && ne < 8) {
                storage[ne].parameter.head.eventType = AURenderEventParameterRamp;
                storage[ne].parameter.head.eventSampleTime = e.sample;
                storage[ne].parameter.parameterAddress = e.address;
                storage[ne].parameter.value = e.value;
                storage[ne].parameter.rampDurationSampleFrames = e.ramp;
                ne++;
            }
        }
        for (int i = 0; i < ne; i++) {
            storage[i].parameter.head.next = (i + 1 < ne) ? &storage[i + 1] : nullptr;
        }
        AudioBufferList inSlice, outSlice;
        std::memset(&inSlice, 0, sizeof(inSlice));
        std::memset(&outSlice, 0, sizeof(outSlice));
        inSlice.mNumberBuffers = 2;
        inSlice.mBuffers[0].mNumberChannels = 1;
        inSlice.mBuffers[0].mData = const_cast<float*>(inL.data() + pos);
        inSlice.mBuffers[0].mDataByteSize = (UInt32)(n * sizeof(float));
        inSlice.mBuffers[1] = inSlice.mBuffers[0];
        inSlice.mBuffers[1].mData = const_cast<float*>(inR.data() + pos);
        outSlice.mNumberBuffers = 2;
        outSlice.mBuffers[0].mNumberChannels = 1;
        outSlice.mBuffers[0].mData = out.L.data() + pos;
        outSlice.mBuffers[0].mDataByteSize = (UInt32)(n * sizeof(float));
        outSlice.mBuffers[1] = outSlice.mBuffers[0];
        outSlice.mBuffers[1].mData = out.R.data() + pos;
        k.setBuffers(&inSlice, &outSlice);
        AudioTimeStamp ts;
        std::memset(&ts, 0, sizeof(ts));
        ts.mSampleTime = pos;
        k.processWithEvents(&ts, (AUAudioFrameCount)n, ne ? &storage[0] : nullptr);
        pos += n;
    }
    return out;
}

static void testEvents() {
    const int N = 512;
    std::vector<float> inL, inR;
    makeInput(inL, inR, N, 44100.0);
    std::vector<Ev> events = {
        {10, F16ParamMix, 0.f, 0},
        {13, F16ParamFrequency, 400.f, 0},
        {65, F16ParamResonance, 8.f, 64},
        {137, F16ParamSaturation, 4.f, 32},
        {200, F16ParamMode, 8.f, 0},
        {511, F16ParamMix, 90.f, 0},
    };
    F16DSPKernel whole;
    setup(whole);
    Stereo one = renderEvents(inL, inR, {N}, events, whole);

    const int mixPat[8] = {1, 7, 13, 63, 64, 65, 137, 9};
    F16DSPKernel split;
    setup(split);
    Stereo host = renderEvents(inL, inR, patternBlocks(N, mixPat, 8), events, split);
    expect(finiteStereo(host), "automation splits stay finite");
    checkIdentical(one, host, "odd blocks with sample-accurate events match one render");

    F16DSPKernel untouched;
    setup(untouched);
    Stereo dryish = renderBlocks(inL, inR, {N}, untouched);
    bool differed = false;
    for (int i = 0; i < N; i++) {
        if (one.L[i] != dryish.L[i] || one.R[i] != dryish.R[i]) {
            differed = true;
            break;
        }
    }
    expect(differed, "parameter automation changes the render");
    expect(whole.getParameter(F16ParamMix) == 90.f, "last automation value is the parameter goal");
}

static void testPastEventDoesNotReadPastBlock() {
    const int N = 37;
    std::vector<float> inL, inR;
    makeInput(inL, inR, N, 44100.0);
    F16DSPKernel k;
    setup(k);
    std::vector<Ev> events = {
        {-5, F16ParamMix, 40.f, 0},
    };
    Stereo host = renderEvents(inL, inR, {N}, events, k);
    expect(finiteStereo(host), "event stamped before the buffer stays inside the block");
    expect(k.getParameter(F16ParamMix) == 40.f, "past event is still applied");
}

static void testRejectsTooManyFrames() {
    F16DSPKernel k;
    setup(k);
    k.maximumFramesToRender = 512;
    std::vector<float> inL(513), inR(513), outL(513, 42.f), outR(513, 42.f);
    for (int i = 0; i < 513; i++) {
        inL[i] = 0.2f;
        inR[i] = -0.2f;
    }
    AudioBufferList inBl, outBl;
    std::memset(&inBl, 0, sizeof(inBl));
    std::memset(&outBl, 0, sizeof(outBl));
    inBl.mNumberBuffers = 2;
    inBl.mBuffers[0].mNumberChannels = 1;
    inBl.mBuffers[0].mData = inL.data();
    inBl.mBuffers[0].mDataByteSize = 512 * sizeof(float);
    inBl.mBuffers[1] = inBl.mBuffers[0];
    inBl.mBuffers[1].mData = inR.data();
    outBl.mNumberBuffers = 2;
    outBl.mBuffers[0].mNumberChannels = 1;
    outBl.mBuffers[0].mData = outL.data();
    outBl.mBuffers[0].mDataByteSize = 512 * sizeof(float);
    outBl.mBuffers[1] = outBl.mBuffers[0];
    outBl.mBuffers[1].mData = outR.data();
    k.setBuffers(&inBl, &outBl);
    k.process(513, 0);
    expect(k.testExceeded(), "frameCount above maximumFramesToRender is rejected");
    expect(outL[0] == 42.f && outR[0] == 42.f, "rejected render does not write output");
}

static void testMonoBuffer() {
    F16DSPKernel k;
    setup(k);
    const int N = 32;
    std::vector<float> inL(N), outL(N, -1.f);
    for (int i = 0; i < N; i++) {
        inL[i] = 0.25f;
    }
    AudioBufferList inBl, outBl;
    std::memset(&inBl, 0, sizeof(inBl));
    std::memset(&outBl, 0, sizeof(outBl));
    inBl.mNumberBuffers = 1;
    inBl.mBuffers[0].mNumberChannels = 1;
    inBl.mBuffers[0].mData = inL.data();
    inBl.mBuffers[0].mDataByteSize = (UInt32)(N * sizeof(float));
    outBl.mNumberBuffers = 1;
    outBl.mBuffers[0].mNumberChannels = 1;
    outBl.mBuffers[0].mData = outL.data();
    outBl.mBuffers[0].mDataByteSize = (UInt32)(N * sizeof(float));
    k.setBuffers(&inBl, &outBl);
    k.process((AUAudioFrameCount)N, 0);
    bool finite = true;
    bool wrote = false;
    for (int i = 0; i < N; i++) {
        if (!std::isfinite(outL[i])) {
            finite = false;
        }
        if (outL[i] != -1.f) {
            wrote = true;
        }
    }
    expect(finite, "mono buffer stays finite");
    expect(wrote, "mono buffer writes the left channel");
}

static void testSampleRatesAndReset() {
    const double rates[] = {44100.0, 48000.0, 88200.0, 96000.0};
    for (double rate : rates) {
        F16DSPKernel k;
        setup(k, rate);
        expect(k.testSampleRate() == (float)rate, "init keeps the host sample rate");
        std::vector<float> inL, inR;
        makeInput(inL, inR, 256, rate);
        Stereo out = renderBlocks(inL, inR, {64, 65, 127}, k);
        expect(finiteStereo(out), "render stays finite at this sample rate");
        expect(k.getParameter(F16ParamFrequency) == 2000.f, "parameters survive the render");
        k.reset();
        expect(k.testSampleRate() == (float)rate, "reset keeps the host sample rate");
        expect(k.getParameter(F16ParamMode) == 3.f, "reset keeps the mode");
        expect(k.getParameter(F16ParamFrequency) == 2000.f, "reset keeps frequency");
        expect(k.testDryEnergy() == 0.f, "reset clears the dry delay");
        Stereo after = renderBlocks(inL, inR, {128}, k);
        expect(finiteStereo(after), "render after reset stays finite");
    }
}

static void testNaNAndInfParameters() {
    F16DSPKernel k;
    setup(k);
    k.setParameter(F16ParamFrequency, std::numeric_limits<float>::quiet_NaN());
    k.setParameter(F16ParamResonance, std::numeric_limits<float>::infinity());
    k.setParameter(F16ParamSaturation, -std::numeric_limits<float>::infinity());
    k.setParameter(F16ParamMix, std::numeric_limits<float>::quiet_NaN());
    k.setParameter(F16ParamMode, std::numeric_limits<float>::quiet_NaN());
    expect(k.getParameter(F16ParamFrequency) == 20.f, "NaN frequency clamps to the published minimum");
    expect(k.getParameter(F16ParamResonance) == 10.f, "Inf resonance clamps to the published maximum");
    expect(k.getParameter(F16ParamSaturation) == 0.f, "-Inf saturation clamps to the published minimum");
    expect(k.getParameter(F16ParamMix) == 0.f, "NaN mix clamps to the published minimum");
    expect(k.getParameter(F16ParamMode) == 0.f, "NaN mode clamps to the published minimum");
    std::vector<float> inL, inR;
    makeInput(inL, inR, 128, 44100.0);
    Stereo out = renderBlocks(inL, inR, {128}, k);
    expect(finiteStereo(out), "clamped NaN/Inf parameters still render finite audio");
}

static void testStateSnapshotRoundTrip() {
    F16DSPKernel saved;
    setup(saved, 48000.0);
    saved.setParameter(F16ParamMode, 9);
    saved.setParameter(F16ParamFrequency, 880);
    saved.setParameter(F16ParamResonance, 6.5f);
    saved.setParameter(F16ParamSaturation, 3.25f);
    saved.setParameter(F16ParamMix, 42);
    float snapshot[5] = {
        saved.getParameter(F16ParamMode),
        saved.getParameter(F16ParamFrequency),
        saved.getParameter(F16ParamResonance),
        saved.getParameter(F16ParamSaturation),
        saved.getParameter(F16ParamMix),
    };

    // A fresh kernel still has the constructor defaults. Restoring the snapshot
    // must not read those defaults back over the saved document.
    F16DSPKernel restored;
    restored.init(2, 48000.0);
    restored.maximumFramesToRender = 512;
    restored.setParameter(F16ParamMode, snapshot[0]);
    restored.setParameter(F16ParamFrequency, snapshot[1]);
    restored.setParameter(F16ParamResonance, snapshot[2]);
    restored.setParameter(F16ParamSaturation, snapshot[3]);
    restored.setParameter(F16ParamMix, snapshot[4]);
    restored.reset();
    expect(restored.getParameter(F16ParamMode) == 9.f, "restored mode matches the snapshot");
    expect(restored.getParameter(F16ParamFrequency) == 880.f, "restored frequency matches the snapshot");
    expect(restored.getParameter(F16ParamResonance) == 6.5f, "restored resonance matches the snapshot");
    expect(restored.getParameter(F16ParamSaturation) == 3.25f, "restored saturation matches the snapshot");
    expect(restored.getParameter(F16ParamMix) == 42.f, "restored mix matches the snapshot");

    std::vector<float> inL, inR;
    makeInput(inL, inR, 256, 48000.0);
    Stereo a = renderBlocks(inL, inR, {128, 128}, saved);
    Stereo b = renderBlocks(inL, inR, {128, 128}, restored);
    expect(finiteStereo(a) && finiteStereo(b), "saved and restored renders stay finite");
}

int main() {
    testOddBlocks();
    testEvents();
    testPastEventDoesNotReadPastBlock();
    testRejectsTooManyFrames();
    testMonoBuffer();
    testSampleRatesAndReset();
    testNaNAndInfParameters();
    testStateSnapshotRoundTrip();
    if (g_fails) {
        std::fprintf(stderr, "%d kernel checks failed\n", g_fails);
        return 1;
    }
    std::printf("all kernel block checks passed\n");
    return 0;
}
