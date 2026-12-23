#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct BunnySpeech BunnySpeech;

/// Opens the voice file. NULL when it does not open. Slow: call it off the main thread.
BunnySpeech *_Nullable bunny_speech_open(const char *_Nonnull path, int threads);

/// Makes one sentence. `style` holds 256 numbers. Returns how many samples there are, 0 when it fails, and a buffer
/// in `out` to hand to `bunny_speech_free_samples`.
size_t bunny_speech_make(BunnySpeech *_Nonnull speech, const int64_t *_Nonnull ids, size_t count,
                         const float *_Nonnull style, float speed, float *_Nullable *_Nonnull out);

void bunny_speech_free_samples(float *_Nullable samples);
void bunny_speech_close(BunnySpeech *_Nullable speech);

#ifdef __cplusplus
}
#endif
