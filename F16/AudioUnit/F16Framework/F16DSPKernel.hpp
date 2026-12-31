/*
	<samplecode>
		<abstract>
			A DSPKernel subclass implementing the realtime signal processing portion of the F16 audio unit.
		</abstract>
	</samplecode>
*/

#ifndef FilterDSPKernel_hpp
#define FilterDSPKernel_hpp

#import "JukeboxTypes.h"
#import "simd.h"
#import "vcf.h"
#import "circular.h"
#import "DSPKernel.hpp"
#import "ParameterRamper.hpp"

static inline float convertBadValuesToZero(float x) {
	/*
		Eliminate denormals, not-a-numbers, and infinities.
		Denormals will fail the first test (absx > 1e-15), infinities will fail 
        the second test (absx < 1e15), and NaNs will fail both tests. Zero will
        also fail both tests, but since it will get set to zero that is OK.
	*/
		
	float absx = fabs(x);

    if (absx > 1e-15 && absx < 1e15) {
		return x;
	}

    return 0.0;
}

enum {
    F16ParamMode = 0,
    F16ParamFrequency,
    F16ParamResonance,
    F16ParamSaturation,
    F16ParamMix,
};

static inline double squared(double x) {
    return x * x;
}

static inline float finiteParameter(float value, float low, float high) {
	// std::min/std::max keep a NaN. A parameter event of NaN or Inf must not
	// reach the filter or the dry/wet mix.
	if (!(value >= low)) {
		return low;
	}
	if (value > high) {
		return high;
	}
	return value;
}

/*
	FilterDSPKernel
	Performs our filter signal processing.
	As a non-ObjC class, this is safe to use from render thread.
*/
class F16DSPKernel : public DSPKernel {
public:
    // MARK: Types
	struct FilterState {
		float x1 = 0.0;
		float x2 = 0.0;
		float y1 = 0.0;
		float y2 = 0.0;
		
		void clear() {
			x1 = 0.0;
			x2 = 0.0;
			y1 = 0.0;
			y2 = 0.0;
		}

		void convertBadStateValuesToZero() {
			/*
				These filters work by feedback. If an infinity or NaN should come 
                into the filter input, the feedback variables can become infinity 
                or NaN which will cause the filter to stop operating. This function
                clears out any bad numbers in the feedback variables.
			*/
			x1 = convertBadValuesToZero(x1);
			x2 = convertBadValuesToZero(x2);
			y1 = convertBadValuesToZero(y1);
			y2 = convertBadValuesToZero(y2);
		}
	};
	
    // MARK: Member Functions

    F16DSPKernel() {
        state = new vcf_t();
        state_prev = new vcf_t();
        outputl = new float[4096];
        outputl_prev = new float[4096];
        outputr = new float[4096];
        outputr_prev = new float[4096];
        cross_fader = 1.0f;
        
        dry_delay_buf_l = new circular_buffer_t(false);
        dry_delay_buf_r = new circular_buffer_t(false);
        
        frequency_value = 1000.0;
        resonance_value = 0.0;
        saturation_value = 0.0;
        mix = 1.0;
        mode_prev = 0;
        mode_check = 0;
        delay_count = 0;
    }
    
    ~F16DSPKernel() {
        delete state;
        delete state_prev;
        delete[] outputl;
        delete[] outputl_prev;
        delete[] outputr;
        delete[] outputr_prev;
        
        delete dry_delay_buf_l;
        delete dry_delay_buf_r;
    }
	
	void init(int channelCount, double inSampleRate) {
		sampleRate = float(inSampleRate);
		if (!(sampleRate >= 1.0f)) {
			sampleRate = 44100.0f;
		}
		nyquist = 0.5 * sampleRate;
		inverseNyquist = 1.0 / nyquist;
		channelCount_ = channelCount;
	}
	
	void reset() {
        // Keep the current parameter goals and the host sample rate from init().
        // Clear filter memory, the dry delay used for latency compensation, and
        // the mode crossfade so a host reset does not leak the previous sound.
        state->reset();
        state_prev->reset();
        dry_delay_buf_l->clear();
        dry_delay_buf_r->clear();
        delay_count = 0;
        cross_fader = 1.0f;
        mode_check = modeValue;
        mode_prev = modeValue;
        frequency_value = frequencyRamper.goal();
        resonance_value = resonanceRamper.goal();
        saturation_value = saturationRamper.goal();
        mix = mixRamper.goal() / 100.0;
        exceededMaximumFrames = false;
	}
	
	void setParameter(AUParameterAddress address, AUValue value) {
        switch (address) {
            case F16ParamMode:
                modeValue = (int)finiteParameter(value, 0.0f, 15.0f);
                break;
            case F16ParamFrequency:
                frequencyRamper.set(finiteParameter(value, 20.0f, 20000.0f));
                break;
            case F16ParamResonance:
                resonanceRamper.set(finiteParameter(value, 0.0f, 10.0f));
                break;
            case F16ParamSaturation:
                saturationRamper.set(finiteParameter(value, 0.0f, 10.0f));
                break;
            case F16ParamMix:
                mixRamper.set(finiteParameter(value, 0.0f, 100.0f));
                break;
        }
	}

	AUValue getParameter(AUParameterAddress address) {
        // Return the goal. It is not thread safe to return the ramping value.
        switch (address) {
            case F16ParamMode:
                return modeValue;
            case F16ParamFrequency:
                return frequencyRamper.goal();
            case F16ParamResonance:
                return resonanceRamper.goal();
            case F16ParamSaturation:
                return saturationRamper.goal();
            case F16ParamMix:
                return mixRamper.goal();
			default:
                return 0.0f;
        }
	}

	void startRamp(AUParameterAddress address, AUValue value, AUAudioFrameCount duration) override {
        switch (address) {
            case F16ParamMode:
                modeValue = (int)finiteParameter(value, 0.0f, 15.0f);
                break;
            case F16ParamFrequency:
                frequencyRamper.startRamp(finiteParameter(value, 20.0f, 20000.0f), duration);
                break;
            case F16ParamResonance:
                resonanceRamper.startRamp(finiteParameter(value, 0.0f, 10.0f), duration);
                break;
            case F16ParamSaturation:
                saturationRamper.startRamp(finiteParameter(value, 0.0f, 10.0f), duration);
                break;
            case F16ParamMix:
                mixRamper.startRamp(finiteParameter(value, 0.0f, 100.0f), duration);
                break;
		}
	}
	
	void setBuffers(AudioBufferList* inBufferList, AudioBufferList* outBufferList) {
		inBufferListPtr = inBufferList;
		outBufferListPtr = outBufferList;
	}
	
	void process(AUAudioFrameCount frameCount, AUAudioFrameCount bufferOffset) override {
        if (!prepareRender(frameCount)) {
            return;
        }
        renderRange(frameCount, bufferOffset);
    }

    void processWithEvents(AudioTimeStamp const *timestamp, AUAudioFrameCount frameCount, AURenderEvent const *events) {
        if (!prepareRender(frameCount)) {
            return;
        }
        DSPKernel::processWithEvents(timestamp, frameCount, events);
    }

private:
    bool prepareRender(AUAudioFrameCount frameCount) {
        if (inBufferListPtr == nullptr || outBufferListPtr == nullptr || frameCount > maximumFramesToRender) {
            exceededMaximumFrames = true;
            return false;
        }
        if (inBufferListPtr->mNumberBuffers < 1 || outBufferListPtr->mNumberBuffers < 1 ||
            inBufferListPtr->mBuffers[0].mData == nullptr || outBufferListPtr->mBuffers[0].mData == nullptr) {
            exceededMaximumFrames = true;
            return false;
        }
        exceededMaximumFrames = false;
        return true;
    }

    void renderRange(AUAudioFrameCount frameCount, AUAudioFrameCount bufferOffset) {
        int mode = modeValue;
        if (mode != mode_check) {
            cross_fader = 0;
            vcf_t *state_swap = state;
            state = state_prev;
            state_prev = state_swap;
            mode_prev = mode_check;
            state->reset();
            float4x32 f_in = {1.0f, 0.0, 0.0, 0.0};
            float4x32 f_out = state->tick_simd(false, 2, sampleRate, false, 0.0, frequency_value, resonance_value, 16, f_in);
            delay_count = 0;
            while (f_out[0] < 0.1 && delay_count < 4094) {
                f_out = state->tick_simd(false, 2, sampleRate, false, 0.0, frequency_value, resonance_value, 16, f_in);
                delay_count++;
            }
            state->reset();
        }
        mode_check = mode;
        
        double iir_new = 0.002f*44100.0f/sampleRate;
        double iir_old = 1.0f - iir_new;

        // For each sample
        for (int i = 0; i < frameCount; i++) {
            frequency_value = iir_old*frequency_value + iir_new*double(frequencyRamper.getStep());
            resonance_value = iir_old*resonance_value + iir_new*double(resonanceRamper.getStep());
            saturation_value = iir_old*saturation_value + iir_new*double(saturationRamper.getStep());
            mix = iir_old*mix + iir_new*double(mixRamper.getStep())/100;
            
            TJBox_Float32 f_gain = 1.0f + 15*saturation_value;
            TJBox_Float32 one_over_two_vt = 0.01f;
            TJBox_Float32 f_undo = one_over_two_vt/tanhf(one_over_two_vt*f_gain);
    
            TJBox_AudioSample *input_buffers[2];
            input_buffers[0] = (float*)inBufferListPtr->mBuffers[0].mData + bufferOffset + i;
            if (inBufferListPtr->mNumberBuffers > 1 && inBufferListPtr->mBuffers[1].mData != nullptr) {
                input_buffers[1] = (float*)inBufferListPtr->mBuffers[1].mData + bufferOffset + i;
            } else {
                input_buffers[1] = input_buffers[0];
            }
            
            TJBox_AudioSample *output_buffers[2];
            output_buffers[0] = outputl + i;
            output_buffers[1] = outputr + i;
            
            dry_delay_buf_l->pushSample(*input_buffers[0]);
            dry_delay_buf_l->popSample();
            dry_delay_buf_r->pushSample(*input_buffers[1]);
            dry_delay_buf_r->popSample();
            
            float4x32 f_in = {*input_buffers[0]*f_gain, *input_buffers[1]*f_gain, 0.0, 0.0};
            float4x32 f_out = state->tick_simd(false, 2, sampleRate, false, 0.0, frequency_value, resonance_value, mode, f_in);
            *output_buffers[0] = (1-mix)*dry_delay_buf_l->delayed(delay_count) + mix*f_undo*f_out[0];
            *output_buffers[1] = (1-mix)*dry_delay_buf_r->delayed(delay_count) + mix*f_undo*f_out[1];
            
            if (cross_fader < 1.0f) {
                output_buffers[0] = outputl_prev + i;
                output_buffers[1] = outputr_prev + i;
                
                float4x32 f_out = state_prev->tick_simd(false, 1, sampleRate, false, 0.0, frequency_value, resonance_value, mode_prev, f_in);
                *output_buffers[0] = (1-mix)*dry_delay_buf_l->delayed(delay_count) + mix*f_undo*f_out[0];
                *output_buffers[1] = (1-mix)*dry_delay_buf_r->delayed(delay_count) + mix*f_undo*f_out[1];
            }
        }
        
        TJBox_AudioSample *output_buffers[2];
        output_buffers[0] = (float*)outBufferListPtr->mBuffers[0].mData + bufferOffset;
        bool stereoOut = outBufferListPtr->mNumberBuffers > 1 && outBufferListPtr->mBuffers[1].mData != nullptr;
        output_buffers[1] = stereoOut ? (float*)outBufferListPtr->mBuffers[1].mData + bufferOffset : nullptr;
        for (int i = 0; i < frameCount; i++) {
            if (cross_fader < 1.0f) {
                output_buffers[0][i] = (1 - cross_fader)*outputl_prev[i] + cross_fader*outputl[i];
                if (stereoOut) {
                    output_buffers[1][i] = (1 - cross_fader)*outputr_prev[i] + cross_fader*outputr[i];
                }
                cross_fader += 1.0f/(sampleRate*0.1f); // 0.1 seconds
            }
            else {
                output_buffers[0][i] = outputl[i];
                if (stereoOut) {
                    output_buffers[1][i] = outputr[i];
                }
            }
        }
    }

public:
	
    // MARK: Member Variables

private:
    vcf_t *state;
    vcf_t *state_prev;
    
    float *outputl;
    float *outputl_prev;
    float *outputr;
    float *outputr_prev;
    
    float cross_fader;
    int mode_prev;
    int mode_check;
    
    int delay_count;
    circular_buffer_t *dry_delay_buf_l;
    circular_buffer_t *dry_delay_buf_r;
	
	float sampleRate = 44100.0;
	float nyquist = 0.5 * sampleRate;
	float inverseNyquist = 1.0 / nyquist;
	
	AudioBufferList* inBufferListPtr = nullptr;
	AudioBufferList* outBufferListPtr = nullptr;
    bool exceededMaximumFrames = false;
    int channelCount_ = 2;

public:
    AUAudioFrameCount maximumFramesToRender = 512;

	// Parameters.
    int modeValue = 0;
    ParameterRamper frequencyRamper = 0.0;
    ParameterRamper resonanceRamper = 0.0;
    ParameterRamper saturationRamper = 0.0;
    ParameterRamper mixRamper = 0.0;
    
    double frequency_value;
    double resonance_value;
    double saturation_value;
    double mix;

#ifdef KERNEL_TEST
    float testSampleRate() const { return sampleRate; }
    int testDelayCount() const { return delay_count; }
    float testCrossFader() const { return cross_fader; }
    bool testExceeded() const { return exceededMaximumFrames; }
    float testDryEnergy() const {
        float energy = 0.0f;
        for (int i = 0; i < 64; i++) {
            float left = dry_delay_buf_l->delayed((TJBox_Float32)i);
            float right = dry_delay_buf_r->delayed((TJBox_Float32)i);
            energy += left * left + right * right;
        }
        return energy;
    }
#endif
};

#endif /* FilterDSPKernel_hpp */
