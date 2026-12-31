// Host-side checks for AUv3F16 state save and restore.
//
// A fresh audio unit still has factory kernel defaults. Restore must apply the
// saved document, including documents written by 1.2.0 that have no
// f16.parameters snapshot. Parameter values are checked through the tree, and
// the kernel is checked by reading the same parameters with the value provider
// left in place. The tree's stored values are checked with the provider removed.

#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>
#import <F16Framework/F16AU.h>

#include <cmath>
#include <cstdio>

static int g_fails = 0;

static void expect(bool ok, const char* msg) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", msg);
        g_fails++;
    }
}

static AudioComponentDescription f16Description() {
    AudioComponentDescription desc = {0};
    desc.componentType = kAudioUnitType_Effect;
    desc.componentSubType = 'fltr';
    desc.componentManufacturer = 'blAm';
    return desc;
}

static AUv3F16* makeUnit() {
    NSError* error = nil;
    AUv3F16* unit = [[AUv3F16 alloc] initWithComponentDescription:f16Description()
                                                         options:0
                                                           error:&error];
    if (unit == nil) {
        std::fprintf(stderr, "FAIL: could not create AUv3F16 (%s)\n",
                     error.localizedDescription.UTF8String);
        g_fails++;
    }
    return unit;
}

static AUParameter* parameterNamed(AUv3F16* unit, NSString* identifier) {
    for (AUParameter* param in unit.parameterTree.allParameters) {
        if ([param.identifier isEqualToString:identifier]) {
            return param;
        }
    }
    return nil;
}

static void setParam(AUv3F16* unit, NSString* identifier, float value) {
    AUParameter* param = parameterNamed(unit, identifier);
    expect(param != nil, "parameter exists");
    [param setValue:value];
}

static float kernelParam(AUv3F16* unit, NSString* identifier) {
    AUParameter* param = parameterNamed(unit, identifier);
    expect(param != nil, "parameter exists");
    return param.value;
}

static float storedParam(AUv3F16* unit, NSString* identifier) {
    AUParameter* param = parameterNamed(unit, identifier);
    expect(param != nil, "parameter exists");
    AUImplementorValueProvider provider = unit.parameterTree.implementorValueProvider;
    // A nil provider makes AUParameter.value return the value stored on the tree.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"
    unit.parameterTree.implementorValueProvider = nil;
#pragma clang diagnostic pop
    float value = param.value;
    unit.parameterTree.implementorValueProvider = provider;
    return value;
}

static void expectNear(float actual, float expected, const char* msg) {
    expect(std::fabs(actual - expected) < 0.001f, msg);
    if (std::fabs(actual - expected) >= 0.001f) {
        std::fprintf(stderr, "  got %.4f expected %.4f\n", actual, expected);
    }
}

static void applySavedSettings(AUv3F16* unit) {
    setParam(unit, @"mode", 9);
    setParam(unit, @"frequency", 880);
    setParam(unit, @"resonance", 6.5f);
    setParam(unit, @"saturation", 3.25f);
    setParam(unit, @"mix", 42);
}

static void expectSavedSettings(AUv3F16* unit, const char* prefix) {
    char msg[160];
    struct Item { NSString* name; float value; } items[] = {
        {@"mode", 9},
        {@"frequency", 880},
        {@"resonance", 6.5f},
        {@"saturation", 3.25f},
        {@"mix", 42},
    };
    for (const Item& item : items) {
        std::snprintf(msg, sizeof(msg), "%s kernel %s", prefix, item.name.UTF8String);
        expectNear(kernelParam(unit, item.name), item.value, msg);
        std::snprintf(msg, sizeof(msg), "%s tree %s", prefix, item.name.UTF8String);
        expectNear(storedParam(unit, item.name), item.value, msg);
    }
}

static void expectAllocatedSettings(AUv3F16* unit, const char* prefix) {
    NSError* error = nil;
    BOOL ok = [unit allocateRenderResourcesAndReturnError:&error];
    expect(ok, "allocate render resources");
    if (!ok) {
        std::fprintf(stderr, "  %s\n", error.localizedDescription.UTF8String);
        return;
    }
    expectSavedSettings(unit, prefix);
    [unit deallocateRenderResources];
}

static void testSnapshotRoundTrip() {
    AUv3F16* source = makeUnit();
    applySavedSettings(source);
    NSDictionary* state = source.fullState;
    expect([state[@"f16.parameters"] isKindOfClass:[NSDictionary class]],
           "fullState stores a parameter snapshot");

    AUv3F16* restored = makeUnit();
    expectNear(kernelParam(restored, @"mix"), 100, "fresh unit starts at the factory mix");
    expectNear(kernelParam(restored, @"frequency"), 2000, "fresh unit starts at the factory frequency");
    restored.fullState = state;
    expectSavedSettings(restored, "snapshot restore");
    expectAllocatedSettings(restored, "snapshot restore after allocate");
}

static void testDocumentRoundTrip() {
    AUv3F16* source = makeUnit();
    applySavedSettings(source);
    NSDictionary* state = source.fullStateForDocument;
    expect([state[@"f16.parameters"] isKindOfClass:[NSDictionary class]],
           "fullStateForDocument stores a parameter snapshot");

    AUv3F16* restored = makeUnit();
    restored.fullStateForDocument = state;
    expectSavedSettings(restored, "document restore");
    expectAllocatedSettings(restored, "document restore after allocate");
}

static NSDictionary* loadState(NSString* path) {
    NSDictionary* state = [NSDictionary dictionaryWithContentsOfFile:path];
    expect(state != nil, "legacy state fixture loads");
    expect(state[@"f16.parameters"] == nil, "legacy document has no snapshot");
    return state;
}

static void testLegacyStateWithoutSnapshot(NSString* statePath, NSString* documentPath) {
    AUv3F16* source = makeUnit();
    applySavedSettings(source);
    NSMutableDictionary* stripped = [source.fullState mutableCopy];
    [stripped removeObjectForKey:@"f16.parameters"];
    [stripped removeObjectForKey:@"f16.version"];
    expect(stripped[@"f16.parameters"] == nil, "stripped document has no snapshot");

    AUv3F16* restored = makeUnit();
    restored.fullState = stripped;
    expectSavedSettings(restored, "stripped legacy restore");

    NSDictionary* legacyState = loadState(statePath);
    AUv3F16* fromState = makeUnit();
    fromState.fullState = legacyState;
    expectSavedSettings(fromState, "1.2.0 fullState restore");
    expectAllocatedSettings(fromState, "1.2.0 fullState after allocate");

    NSDictionary* legacyDocument = loadState(documentPath);
    AUv3F16* fromDocument = makeUnit();
    fromDocument.fullStateForDocument = legacyDocument;
    expectSavedSettings(fromDocument, "1.2.0 document restore");
    expectAllocatedSettings(fromDocument, "1.2.0 document after allocate");
}

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            std::fprintf(stderr, "usage: au_state_restore_test <1.2.0 fullState plist> <1.2.0 document plist>\n");
            return 2;
        }
        testSnapshotRoundTrip();
        testDocumentRoundTrip();
        testLegacyStateWithoutSnapshot(@(argv[1]), @(argv[2]));
        if (g_fails) {
            std::fprintf(stderr, "%d state restore checks failed\n", g_fails);
            return 1;
        }
        std::printf("all state restore checks passed\n");
        return 0;
    }
}
