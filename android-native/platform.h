#ifndef CHORDREADER_PLATFORM_H
#define CHORDREADER_PLATFORM_H

#include <stddef.h>
#include <stdint.h>

/* Ordinary C at the Android/JNI ABI boundary. Application state and musical
 * decisions belong to the runtime provider, never to these transport records. */
typedef struct Platform Platform;
typedef struct { char *title, *body; const char *error; } PickedDocument;
typedef struct { const char *identifier, *label; int new_row; } UiAction;
typedef struct { int beginning, ending; } UiSpan; /* UTF-16 code units */
typedef struct {
    const char *title, *notice, *body, *edit_title;
    const char *active, *title_hint, *body_hint;
    int editable, text_size, keep_screen_on, title_only, separate_panel;
    /* Positive per-reader identity of the immutable text + UTF-16 spans.
     * Zero requests an uncached presentation. */
    int64_t chart_revision;
    const UiAction *actions;
    size_t action_count;
    size_t fixed_action_count;
    const UiSpan *spans;
    size_t span_count;
    const int *frets;
    size_t string_count;
    int base_fret;
} UiScreen;

void platform_present(Platform *, const UiScreen *);
int platform_has_chart(Platform *, const UiScreen *);
void platform_scroll(Platform *, int);
int platform_scroll_position(Platform *);
void platform_share(Platform *, const char *, const char *);
int platform_export(Platform *, const char *, const char *, size_t);
int platform_choose_file(Platform *);
int platform_search_ib(Platform *, const char *);
int platform_pick_chart(Platform *, const char *);
int platform_fetch(Platform *, const char *, const char *);
int platform_library_matches(Platform *, const char *, size_t);
char *platform_read(Platform *, const char *);
int platform_write(Platform *, const char *, const char *, size_t);
/* The activity alone can commit a synchronized library stage. Poll returns
 * -1 while pending, 0 on failure or absence, and 1 when ready. */
int platform_stage_library(Platform *, const char *, size_t);
int platform_poll_library(Platform *);
int platform_finish_library(Platform *, int commit);
char *platform_asset(Platform *, const char *, size_t *);
int platform_load_idric(Platform *);
int platform_pitch_step(Platform *, int, int);
char *platform_accidental_symbol(Platform *, const char *);
char *platform_application_request(Platform *, const char *);
/* One pending result per reader. The returned text is valid until discard. */
typedef struct CheckedRequest CheckedRequest;
CheckedRequest *platform_request_async(Platform *, const char *);
const char *platform_poll_request(Platform *, CheckedRequest *);
void platform_discard_request(Platform *, CheckedRequest *);

/* Presentation provider entry points. The candidate's musical/state operations
 * require the checked managed Idriç export through JNI. */
void *reader_start(Platform *);
void reader_event(void *, const char *, const char *, const char *);
void reader_documents(void *, const PickedDocument *, size_t);
void reader_tick(void *, unsigned);
void reader_stop(void *);

#endif
