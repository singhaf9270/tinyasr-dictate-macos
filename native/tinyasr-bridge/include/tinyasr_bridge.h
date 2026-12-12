#ifndef TINYASR_BRIDGE_H
#define TINYASR_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct TinyASRHandle TinyASRHandle;
typedef struct TinyASRStream TinyASRStream;

const char* tinyasr_bridge_version(void);

TinyASRHandle* tinyasr_engine_load(
    const char* asr_path,
    const char* vad_path,
    const char* para_path,
    char** err_out
);

void tinyasr_engine_unload(TinyASRHandle* handle);

TinyASRStream* tinyasr_stream_create(
    TinyASRHandle* handle,
    const char* langs_csv,
    const char* start_lang,
    char** err_out
);

char* tinyasr_stream_accept_pcm_f32(
    TinyASRStream* stream,
    const float* samples,
    size_t len
);

char* tinyasr_stream_finalize(TinyASRStream* stream);
void tinyasr_stream_destroy(TinyASRStream* stream);

char* tinyasr_transcribe_pcm_f32(
    TinyASRHandle* handle,
    const float* samples,
    size_t len,
    const char* langs_csv,
    const char* start_lang,
    char** err_out
);

void tinyasr_string_free(char* ptr);

#ifdef __cplusplus
}
#endif

#endif /* TINYASR_BRIDGE_H */
