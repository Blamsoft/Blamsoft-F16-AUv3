/*
	Copyright (C) 2015 Apple Inc. All Rights Reserved.
	See LICENSE.txt for this sample’s licensing information
	
	Abstract:
	An AUAudioUnit subclass. Illustrates parameter management and rendering, including in-place processing and buffer management.
*/

#import "F16AU.h"
#import <AVFoundation/AVFoundation.h>
#import "F16DSPKernel.hpp"
#import "BufferedAudioBus.hpp"

@interface AUv3F16 ()

@property AUAudioUnitBus *outputBus;
@property AUAudioUnitBusArray *inputBusArray;
@property AUAudioUnitBusArray *outputBusArray;

@property (nonatomic, readwrite) AUParameterTree *parameterTree;

@end


static NSString * const kF16ParametersKey = @"f16.parameters";
static NSString * const kF16VersionKey = @"f16.version";

@implementation AUv3F16 {
	// C++ members need to be ivars; they would be copied on access if they were properties.
    F16DSPKernel _kernel;

    BufferedInputBus _inputBus;
    BOOL _restoringState;
}
@synthesize parameterTree = _parameterTree;

- (instancetype)initWithComponentDescription:(AudioComponentDescription)componentDescription options:(AudioComponentInstantiationOptions)options error:(NSError **)outError {
    self = [super initWithComponentDescription:componentDescription options:options error:outError];

    if (self == nil) {
    	return nil;
    }
	
	// Initialize a default format for the busses.
    AVAudioFormat *defaultFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100. channels:2];

	// Create a DSP kernel to handle the signal processing.
	_kernel.init(defaultFormat.channelCount, defaultFormat.sampleRate);
    
    // Create AUParameters
    
    // Mode Boxes
    AUParameter *modeParam = [AUParameterTree createParameterWithIdentifier:@"mode"
                                                                                  name:@"Mode"
                                                                               address:F16ParamMode
                                                                                   min:0
                                                                                   max:15
                                                                                  unit:kAudioUnitParameterUnit_Indexed
                                                                              unitName:nil
                                                                                 flags:0 | kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable
                                                                          valueStrings:@[@"1 Pole Low", @"2 Pole Low", @"3 Pole Low", @"4 Pole Low",
                                                                                         @"1 Pole High", @"2 Pole High", @"3 Pole High", @"4 Pole High",
                                                                                         @"2 Pole Band", @"4 Pole Band",
                                                                                         @"2 Pole Notch", @"3 Pole Phase",
                                                                                         @"2 High + 1 Low", @"3 High + 1 Low", @"2 Notch + 1 Low", @"3 Phase + 1 Low"]
                                                                   dependentParameters:nil];
    // Linear Sliders
    AUParameter *saturationParam = [AUParameterTree createParameterWithIdentifier:@"saturation"
                                                                            name:@"Saturation"
                                                                         address:F16ParamSaturation
                                                                             min:0.0
                                                                             max:10.0
                                                                            unit:kAudioUnitParameterUnit_Generic
                                                                        unitName:nil
                                                                           flags:0 | kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable
                                                                    valueStrings:nil
                                                             dependentParameters:nil];
    AUParameter *resonanceParam = [AUParameterTree createParameterWithIdentifier:@"resonance"
                                                                            name:@"Resonance"
                                                                         address:F16ParamResonance
                                                                             min:0.0
                                                                             max:10.0
                                                                            unit:kAudioUnitParameterUnit_Generic
                                                                        unitName:nil
                                                                           flags:0 | kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable
                                                                    valueStrings:nil
                                                             dependentParameters:nil];
    
    // Circular Sliders
    AUParameter *frequencyParam = [AUParameterTree createParameterWithIdentifier:@"frequency"
                                                                      name:@"Frequency"
                                                                   address:F16ParamFrequency
                                                                       min:20.0
                                                                       max:20000.0
                                                                      unit:kAudioUnitParameterUnit_Hertz
                                                                  unitName:nil
                                                                     flags:kAudioUnitParameterFlag_DisplayLogarithmic | kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable
                                                              valueStrings:nil
                                                       dependentParameters:nil];

    AUParameter *mixParam = [AUParameterTree createParameterWithIdentifier:@"mix"
                                                                      name:@"Mix"
                                                                   address:F16ParamMix
                                                                       min:0.0
                                                                       max:100.0
                                                                      unit:kAudioUnitParameterUnit_Percent
                                                                  unitName:nil
                                                                     flags:0 | kAudioUnitParameterFlag_IsReadable | kAudioUnitParameterFlag_IsWritable
                                                              valueStrings:nil
                                                       dependentParameters:nil];
    
    
    // Initialize the parameter values.
    modeParam.value = 3;
    frequencyParam.value = 2000;
    resonanceParam.value = 2;
    saturationParam.value = 1;
    mixParam.value = 100;
	
    _kernel.setParameter(F16ParamMode, modeParam.value);
    _kernel.setParameter(F16ParamFrequency, frequencyParam.value);
    _kernel.setParameter(F16ParamResonance, resonanceParam.value);
    _kernel.setParameter(F16ParamSaturation, saturationParam.value);
    _kernel.setParameter(F16ParamMix, mixParam.value);
	
	// Create the parameter tree.
    _parameterTree = [AUParameterTree createTreeWithChildren:@[
           modeParam,
           frequencyParam,
           resonanceParam,
           saturationParam,
           mixParam,
	]];

    // Make a local pointer to the kernel to avoid capturing self.
    __block F16DSPKernel *dspKernel = &_kernel;
    
    // implementorValueProvider is called when the value needs to be refreshed.
    _parameterTree.implementorValueProvider = ^(AUParameter *param) {
        return dspKernel->getParameter(param.address);
    };
    
    // implementorValueObserver is called when a parameter changes value.
    _parameterTree.implementorValueObserver = ^(AUParameter *param, AUValue value) {
        dspKernel->setParameter(param.address, value);
    };
    
    // A function to provide string representations of parameter values.
    _parameterTree.implementorStringFromValueCallback = ^(AUParameter *param, const AUValue *__nullable valuePtr) {
        AUValue value = valuePtr == nil ? param.value : *valuePtr;
        
        //switch (param.address) {
        return [NSString stringWithFormat:@"%.2f", value];
        //}
    };
    
	// Create the input and output busses.
	_inputBus.init(defaultFormat, 8);
    _outputBus = [[AUAudioUnitBus alloc] initWithFormat:defaultFormat error:nil];

	// Create the input and output bus arrays.
	_inputBusArray  = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput  busses: @[_inputBus.bus]];
	_outputBusArray = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses: @[_outputBus]];

	self.maximumFramesToRender = 512;
    _kernel.maximumFramesToRender = self.maximumFramesToRender;
	
	return self;
}

// Parameter-tree restore reads values through implementorValueProvider, which
// returns the kernel. On a fresh load the kernel still has the factory
// defaults, so writing those values back erases the document GarageBand just
// restored. Snapshots below are the kernel goals captured at save time, and
// restore writes them with setValue: (the observer updates the kernel) instead
// of reading param.value.

- (NSDictionary<NSString *, NSNumber *> *)f16_parameterSnapshot {
    NSMutableDictionary<NSString *, NSNumber *> *snapshot = [NSMutableDictionary dictionary];
    for (AUParameter *param in _parameterTree.allParameters) {
        snapshot[param.identifier] = @(_kernel.getParameter(param.address));
    }
    return snapshot;
}

- (void)f16_applySnapshot:(NSDictionary *)snapshot {
    for (AUParameter *param in _parameterTree.allParameters) {
        id value = snapshot[param.identifier];
        if ([value isKindOfClass:[NSNumber class]]) {
            param.value = [(NSNumber *)value floatValue];
        }
    }
}

- (void)f16_syncKernelFromStoredValues {
    AUImplementorValueProvider provider = _parameterTree.implementorValueProvider;
    _parameterTree.implementorValueProvider = nil;
    for (AUParameter *param in _parameterTree.allParameters) {
        [param setValue:param.value];
    }
    _parameterTree.implementorValueProvider = provider;
}

- (NSMutableDictionary<NSString *, id> *)f16_annotatedState:(NSDictionary<NSString *, id> *)state {
    NSMutableDictionary<NSString *, id> *annotated = state ? [state mutableCopy] : [NSMutableDictionary dictionary];
    annotated[kF16ParametersKey] = [self f16_parameterSnapshot];
    annotated[kF16VersionKey] = @1;
    return annotated;
}

- (void)f16_restoreState:(NSDictionary<NSString *, id> *)fullState document:(BOOL)document {
    if (_restoringState) {
        if (document) {
            [super setFullStateForDocument:fullState];
        } else {
            [super setFullState:fullState];
        }
        return;
    }
    _restoringState = YES;
    id snapshot = fullState[kF16ParametersKey];
    if (document) {
        [super setFullStateForDocument:fullState];
    } else {
        [super setFullState:fullState];
    }
    if ([snapshot isKindOfClass:[NSDictionary class]]) {
        [self f16_applySnapshot:snapshot];
    } else {
        // Documents saved by 1.2.0 have only the parameter-tree archive.
        [self f16_syncKernelFromStoredValues];
    }
    _restoringState = NO;
}

#pragma mark - AUAudioUnit Overrides

- (NSDictionary<NSString *,id> *)fullState {
    return [self f16_annotatedState:[super fullState]];
}

- (NSDictionary<NSString *,id> *)fullStateForDocument {
    // GarageBand saves the song with this property, then restores it on reopen.
    return [self f16_annotatedState:[super fullStateForDocument]];
}

- (void)setFullState:(NSDictionary<NSString *,id> *)fullState {
    [self f16_restoreState:fullState document:NO];
}

- (void)setFullStateForDocument:(NSDictionary<NSString *,id> *)fullStateForDocument {
    [self f16_restoreState:fullStateForDocument document:YES];
}

- (AUAudioUnitBusArray *)inputBusses {
    return _inputBusArray;
}

- (AUAudioUnitBusArray *)outputBusses {
    return _outputBusArray;
}

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)outError {
	if (![super allocateRenderResourcesAndReturnError:outError]) {
		return NO;
	}
	
    if (self.outputBus.format.channelCount != _inputBus.bus.format.channelCount) {
        if (outError) {
            *outError = [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudioUnitErr_FailedInitialization userInfo:nil];
        }
        // Notify superclass that initialization was not successful
        self.renderResourcesAllocated = NO;
        
        return NO;
    }
	
	_inputBus.allocateRenderResources(self.maximumFramesToRender);
	
	_kernel.maximumFramesToRender = self.maximumFramesToRender;
	_kernel.init(self.outputBus.format.channelCount, self.outputBus.format.sampleRate);
	_kernel.reset();
	
	/*	
		While rendering, we want to schedule all parameter changes. Setting them 
        off the render thread is not thread safe.
	*/
    
    // BUG in scheduleParameterBlock
	//__block AUScheduleParameterBlock scheduleParameter = self.scheduleParameterBlock;
	
	// Ramp over 20 milliseconds.
	//__block AUAudioFrameCount rampTime = AUAudioFrameCount(0.02 * self.outputBus.format.sampleRate);
	
	//self.parameterTree.implementorValueObserver = ^(AUParameter *param, AUValue value) {
	//	scheduleParameter(AUEventSampleTimeImmediate, rampTime, param.address, value);
	//};
	
	return YES;
}
	
- (void)deallocateRenderResources {
	[super deallocateRenderResources];
	
	_inputBus.deallocateRenderResources();
	
	// Make a local pointer to the kernel to avoid capturing self.
	__block F16DSPKernel *filterKernel = &_kernel;

	// Go back to setting parameters instead of scheduling them.
	self.parameterTree.implementorValueObserver = ^(AUParameter *param, AUValue value) {
		filterKernel->setParameter(param.address, value);
	};
}
	
- (AUInternalRenderBlock)internalRenderBlock {
	/*
		Capture in locals to avoid ObjC member lookups. If "self" is captured in
        render, we're doing it wrong.
	*/
	__block F16DSPKernel *state = &_kernel;
	__block BufferedInputBus *input = &_inputBus;
    
    return ^AUAudioUnitStatus(
			 AudioUnitRenderActionFlags *actionFlags,
			 const AudioTimeStamp       *timestamp,
			 AVAudioFrameCount           frameCount,
			 NSInteger                   outputBusNumber,
			 AudioBufferList            *outputData,
			 const AURenderEvent        *realtimeEventListHead,
			 AURenderPullInputBlock      pullInputBlock) {
		if (frameCount > state->maximumFramesToRender) {
			return kAudioUnitErr_TooManyFramesToProcess;
		}

		AudioUnitRenderActionFlags pullFlags = 0;

		AUAudioUnitStatus err = input->pullInput(&pullFlags, timestamp, frameCount, 0, pullInputBlock);
		
        if (err != 0) {
			return err;
		}
		
		AudioBufferList *inAudioBufferList = input->mutableAudioBufferList;
		
		/* 
			If the caller passed non-nil output pointers, use those. Otherwise,     
            process in-place in the input buffer. If your algorithm cannot process 
            in-place, then you will need to preallocate an output buffer and use 
            it here.
		*/
		AudioBufferList *outAudioBufferList = outputData;
		if (outAudioBufferList->mBuffers[0].mData == nullptr) {
			for (UInt32 i = 0; i < outAudioBufferList->mNumberBuffers; ++i) {
				outAudioBufferList->mBuffers[i].mData = inAudioBufferList->mBuffers[i].mData;
			}
		}
		
		state->setBuffers(inAudioBufferList, outAudioBufferList);
		state->processWithEvents(timestamp, frameCount, realtimeEventListHead);

		return noErr;
	};
}
@end


