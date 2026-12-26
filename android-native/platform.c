/* SPDX-License-Identifier: GPL-3.0-or-later
 * Android platform adapter; ordinary C is deliberately confined to this ABI.
 */
#include "platform.h"
#include "dex-cache.h"
#include "library-match.h"
#include "native/presentation/charcoal.h"
#include <android/asset_manager.h>
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <android/looper.h>
#include <android/native_activity.h>
#include <errno.h>
#include <fcntl.h>
#include <jni.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/stat.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>

/* This cache belongs to a single Activity. It contains only rendered widgets
 * and their presentation properties, never song or navigation state. */
typedef struct {
    jobject button;
    char *identifier, *label;
    int new_row, selected;
} RenderedAction;
typedef struct {
    jobject rows;
    RenderedAction *items;
    size_t count;
    int ready;
} ButtonGroup;
typedef struct {
    int64_t revision;
    size_t body_bytes;
    int text_size;
    jobject root, heading, notice, panel, body;
    char *heading_text, *notice_text;
    ButtonGroup fixed, extra;
} ReaderViews;

typedef struct {
    jclass idric_class;
    jmethodID pitch_up, pitch_down, accidental_symbol, application_request;
} ManagedCore;

struct Platform {
    ANativeActivity *activity;
    jobject title_entry, body_entry, scroll_view, listener;
    ReaderViews views;
    ManagedCore core;
    int load_failed;
    unsigned core_calls[4];
    unsigned char application_commands[256];
    int scroll_pending, requested_scroll, scroll_observed;
    struct LibraryStage *library_stage;
    char *pending_export;
    size_t pending_export_size;
    jobject picker_resolver, picker_uris;
    void *reader;
    int timer, completion, mailbox[2];
    ALooper *looper;
    atomic_int references;
    pthread_mutex_t lifetime;
    atomic_int alive;
    struct Platform *next;
};
typedef struct {
    Platform *platform;
    JavaVM *vm;
    char *url, *ticket, *text, *problem;
    PickedDocument *documents;
    size_t document_count;
} FetchRequest;
static Platform *activities;

/* Monotonic stage timings are diagnostic only; no chart contents are logged. */
static uint64_t monotonic_millis(void) {
    struct timespec now = {0};
    if (clock_gettime(CLOCK_MONOTONIC, &now)) return 0;
    return (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
}

static void report(JNIEnv *env, const char *operation) {
    if ((*env)->ExceptionCheck(env)) {
        __android_log_print(ANDROID_LOG_ERROR, "ChordReader", "PLATFORM_FAIL %s", operation);
        (*env)->ExceptionDescribe(env);
        (*env)->ExceptionClear(env);
    }
}
static jmethodID method(JNIEnv *env, jobject object, const char *name, const char *signature) {
    jclass type = (*env)->GetObjectClass(env, object);
    jmethodID result = (*env)->GetMethodID(env, type, name, signature);
    (*env)->DeleteLocalRef(env, type);
    return result;
}

/* JNI's NewStringUTF uses modified UTF-8. Decode ordinary UTF-8 explicitly so
 * supplementary music symbols and emoji survive the Android text boundary. */
static jstring android_text(JNIEnv *env, const char *text) {
    size_t length = strlen(text);
    jchar *units = malloc((length + 1) * sizeof *units);
    if (!units) return NULL;
    size_t output = 0;
    for (size_t index = 0; index < length;) {
        unsigned char first = (unsigned char)text[index++];
        uint32_t scalar = first;
        unsigned continuation = 0;
        uint32_t minimum = 0;
        if (first < 0x80) { }
        else if (first >= 0xc2 && first <= 0xdf) { scalar = first & 31; continuation = 1; minimum = 0x80; }
        else if (first >= 0xe0 && first <= 0xef) { scalar = first & 15; continuation = 2; minimum = 0x800; }
        else if (first >= 0xf0 && first <= 0xf4) { scalar = first & 7; continuation = 3; minimum = 0x10000; }
        else { scalar = 0xfffd; }
        unsigned consumed = 0;
        while (consumed < continuation && index < length &&
               ((unsigned char)text[index] & 0xc0) == 0x80) {
            scalar = (scalar << 6) | ((unsigned char)text[index++] & 63);
            ++consumed;
        }
        if (consumed != continuation || scalar < minimum || scalar > 0x10ffff ||
            (scalar >= 0xd800 && scalar <= 0xdfff)) scalar = 0xfffd;
        if (scalar < 0x10000) units[output++] = (jchar)scalar;
        else {
            scalar -= 0x10000;
            units[output++] = (jchar)(0xd800 + (scalar >> 10));
            units[output++] = (jchar)(0xdc00 + (scalar & 1023));
        }
    }
    jstring result = (*env)->NewString(env, units, (jsize)output);
    free(units);
    return result;
}
static char *native_text(JNIEnv *env, jstring text) {
    if (!text) return strdup("");
    jsize length = (*env)->GetStringLength(env, text);
    const jchar *units = (*env)->GetStringChars(env, text, NULL);
    if (!units) return NULL;
    char *result = malloc((size_t)length * 3 + 1);
    if (!result) { (*env)->ReleaseStringChars(env, text, units); return NULL; }
    size_t output = 0;
    for (jsize index = 0; index < length; ++index) {
        uint32_t scalar = units[index];
        if (!scalar) {
            free(result); (*env)->ReleaseStringChars(env, text, units); errno = EILSEQ; return NULL;
        }
        if (scalar >= 0xd800 && scalar <= 0xdbff && index + 1 < length &&
            units[index + 1] >= 0xdc00 && units[index + 1] <= 0xdfff)
            scalar = 0x10000 + ((scalar - 0xd800) << 10) + units[++index] - 0xdc00;
        else if (scalar >= 0xd800 && scalar <= 0xdfff) scalar = 0xfffd;
        if (scalar < 0x80) result[output++] = (char)scalar;
        else if (scalar < 0x800) {
            result[output++] = (char)(0xc0 | (scalar >> 6));
            result[output++] = (char)(0x80 | (scalar & 63));
        } else if (scalar < 0x10000) {
            result[output++] = (char)(0xe0 | (scalar >> 12));
            result[output++] = (char)(0x80 | ((scalar >> 6) & 63));
            result[output++] = (char)(0x80 | (scalar & 63));
        } else {
            result[output++] = (char)(0xf0 | (scalar >> 18));
            result[output++] = (char)(0x80 | ((scalar >> 12) & 63));
            result[output++] = (char)(0x80 | ((scalar >> 6) & 63));
            result[output++] = (char)(0x80 | (scalar & 63));
        }
    }
    result[output] = 0;
    (*env)->ReleaseStringChars(env, text, units);
    return result;
}
static jobject view(Platform *platform, const char *name) {
    JNIEnv *env = platform->activity->env;
    jclass type = (*env)->FindClass(env, name);
    jobject result = (*env)->NewObject(env, type,
        (*env)->GetMethodID(env, type, "<init>", "(Landroid/content/Context;)V"),
        platform->activity->clazz);
    (*env)->DeleteLocalRef(env, type);
    return result;
}
static void set_text(JNIEnv *env, jobject object, const char *text) {
    jstring value = android_text(env, text ? text : "");
    (*env)->CallVoidMethod(env, object, method(env, object, "setText", "(Ljava/lang/CharSequence;)V"), value);
    (*env)->CallVoidMethod(env, object, method(env, object, "setTextColor", "(I)V"), (jint)CHARCOAL_TEXT);
    (*env)->DeleteLocalRef(env, value);
}
static void set_hint(JNIEnv *env, jobject entry, const char *hint) {
    jstring text = android_text(env, hint);
    (*env)->CallVoidMethod(env, entry, method(env, entry, "setHint", "(Ljava/lang/CharSequence;)V"), text);
    (*env)->DeleteLocalRef(env, text);
}
/* Use the reader hierarchy from the blue/charcoal candidate. Preserve native
 * press feedback and target sizes. Background tint is available from API 21. */
static void style_button(Platform *platform, jobject button, const UiScreen *screen, const char *id) {
    JNIEnv *env = platform->activity->env;
    int selected = !strcmp(id, screen->active);
    int primary = screen->separate_panel
        ? (!strcmp(id, "library") || !strcmp(id, "scroll") || !strcmp(id, "down") || !strcmp(id, "up"))
        : (selected || !strcmp(id, "save") || !strcmp(id, "back-reader") ||
            !strcmp(id, "choose-file") || !strcmp(id, "pick-chart"));
    int destructive = !strncmp(id, "delete-", 7) || !strncmp(id, "confirm-delete-", 15);
    jint background = primary ? (jint)0xff215da2 : selected ? (jint)0xff415269 : (jint)0xff303236;
    jint foreground = destructive ? (jint)CHARCOAL_ERROR :
        (primary || selected) ? (jint)0xffffffff : (jint)0xffd0d2d5;
    (*env)->CallVoidMethod(env, button, method(env, button, "setSelected", "(Z)V"),
        selected ? JNI_TRUE : JNI_FALSE);
    if (platform->activity->sdkVersion >= 21) {
        jclass colors = (*env)->FindClass(env, "android/content/res/ColorStateList");
        jobject tint = (*env)->CallStaticObjectMethod(env, colors,
            (*env)->GetStaticMethodID(env, colors, "valueOf", "(I)Landroid/content/res/ColorStateList;"),
            background);
        (*env)->CallVoidMethod(env, button, method(env, button, "setBackgroundTintList",
            "(Landroid/content/res/ColorStateList;)V"), tint);
        (*env)->DeleteLocalRef(env, tint);
        (*env)->DeleteLocalRef(env, colors);
    } else {
        (*env)->CallVoidMethod(env, button, method(env, button, "setBackgroundColor", "(I)V"), background);
    }
    (*env)->CallVoidMethod(env, button, method(env, button, "setTextColor", "(I)V"), foreground);
}
static char *entry_text(JNIEnv *env, jobject object) {
    if (!object) return strdup("");
    jobject editable = (*env)->CallObjectMethod(env, object,
        method(env, object, "getText", "()Landroid/text/Editable;"));
    jstring text = (*env)->CallObjectMethod(env, editable,
        method(env, editable, "toString", "()Ljava/lang/String;"));
    char *result = native_text(env, text);
    (*env)->DeleteLocalRef(env, text);
    (*env)->DeleteLocalRef(env, editable);
    return result;
}
static void add(JNIEnv *env, jobject parent, jobject child, int width, int height) {
    jclass type = (*env)->FindClass(env, "android/widget/LinearLayout$LayoutParams");
    jobject parameters = (*env)->NewObject(env, type,
        (*env)->GetMethodID(env, type, "<init>", "(II)V"), width, height);
    (*env)->CallVoidMethod(env, parent,
        method(env, parent, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V"), child, parameters);
    (*env)->DeleteLocalRef(env, parameters);
    (*env)->DeleteLocalRef(env, type);
}
static void keep(JNIEnv *env, jobject *slot, jobject value) {
    if (*slot) (*env)->DeleteGlobalRef(env, *slot);
    *slot = value ? (*env)->NewGlobalRef(env, value) : NULL;
}

static void add_button(JNIEnv *env, jobject row, jobject button, const UiScreen *screen, size_t index) {
    /* Give Songs 40% of the reader's top row and the pitch steps 30% each.
     * The regular Android button height, scaled text and wrapping are retained. */
    jfloat weight = 1.0f;
    if (screen->separate_panel && index < screen->fixed_action_count) {
        const char *id = screen->actions[index].identifier;
        if (!strcmp(id, "library")) {
            weight = 4.0f;
            (*env)->CallVoidMethod(env, button, method(env, button, "setTextSize", "(F)V"), 16.0f);
        } else if (!strcmp(id, "down") || !strcmp(id, "up")) {
            weight = 3.0f;
            (*env)->CallVoidMethod(env, button, method(env, button, "setTextSize", "(F)V"), 12.0f);
        }
    }
    jclass type = (*env)->FindClass(env, "android/widget/LinearLayout$LayoutParams");
    jobject parameters = (*env)->NewObject(env, type,
        (*env)->GetMethodID(env, type, "<init>", "(IIF)V"), 0, -2, weight);
    (*env)->CallVoidMethod(env, row,
        method(env, row, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V"), button, parameters);
    (*env)->DeleteLocalRef(env, parameters);
    (*env)->DeleteLocalRef(env, type);
}

/* The provider supplies already selected absolute fret positions. This
 * renderer makes no chord, spelling, instrument or fingering decisions. */
static jobject diagram_image(Platform *platform, const UiScreen *screen) {
    JNIEnv *env = platform->activity->env;
    if (!screen->frets || screen->string_count < 2 || screen->string_count > 12) return NULL;
    jclass bitmap_type = (*env)->FindClass(env, "android/graphics/Bitmap");
    jclass config_type = (*env)->FindClass(env, "android/graphics/Bitmap$Config");
    jobject config = (*env)->GetStaticObjectField(env, config_type,
        (*env)->GetStaticFieldID(env, config_type, "ARGB_8888", "Landroid/graphics/Bitmap$Config;"));
    jobject bitmap = (*env)->CallStaticObjectMethod(env, bitmap_type,
        (*env)->GetStaticMethodID(env, bitmap_type, "createBitmap", "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;"),
        320, 230, config);
    jclass canvas_type = (*env)->FindClass(env, "android/graphics/Canvas");
    jobject canvas = (*env)->NewObject(env, canvas_type,
        (*env)->GetMethodID(env, canvas_type, "<init>", "(Landroid/graphics/Bitmap;)V"), bitmap);
    jclass paint_type = (*env)->FindClass(env, "android/graphics/Paint");
    jobject paint = (*env)->NewObject(env, paint_type, (*env)->GetMethodID(env, paint_type, "<init>", "(I)V"), 1);
    (*env)->CallVoidMethod(env, canvas, method(env, canvas, "drawColor", "(I)V"), (jint)CHARCOAL_BACKGROUND);
    (*env)->CallVoidMethod(env, paint, method(env, paint, "setColor", "(I)V"), (jint)CHARCOAL_TEXT);
    (*env)->CallVoidMethod(env, paint, method(env, paint, "setStrokeWidth", "(F)V"), 2.0f);
    (*env)->CallVoidMethod(env, paint, method(env, paint, "setTextSize", "(F)V"), 20.0f);
    jmethodID line = method(env, canvas, "drawLine", "(FFFFLandroid/graphics/Paint;)V");
    jmethodID circle = method(env, canvas, "drawCircle", "(FFFLandroid/graphics/Paint;)V");
    jmethodID label = method(env, canvas, "drawText", "(Ljava/lang/String;FFLandroid/graphics/Paint;)V");
    for (size_t string = 0; string < screen->string_count; ++string) {
        float x = 45.0f + (float)string * 230.0f / (float)(screen->string_count - 1);
        (*env)->CallVoidMethod(env, canvas, line, x, 45.0f, x, 195.0f, paint);
        int fret = screen->frets[string];
        if (fret > 0) {
            float y = 45.0f + ((float)(fret - screen->base_fret) + 0.5f) * 30.0f;
            if (y >= 45 && y <= 195) (*env)->CallVoidMethod(env, canvas, circle, x, y, 9.0f, paint);
        } else {
            jstring symbol = android_text(env, fret < 0 ? "×" : "○");
            (*env)->CallVoidMethod(env, canvas, label, symbol, x - 7.0f, 30.0f, paint);
            (*env)->DeleteLocalRef(env, symbol);
        }
    }
    for (int fret = 0; fret <= 5; ++fret) {
        float y = 45.0f + (float)fret * 30.0f;
        (*env)->CallVoidMethod(env, canvas, line, 45.0f, y, 275.0f, y, paint);
    }
    char number[32]; snprintf(number, sizeof number, "%d", screen->base_fret);
    (*env)->CallVoidMethod(env, canvas, label, android_text(env, number), 12.0f, 66.0f, paint);
    jobject image = view(platform, "android/widget/ImageView");
    (*env)->CallVoidMethod(env, image, method(env, image, "setImageBitmap", "(Landroid/graphics/Bitmap;)V"), bitmap);
    return image;
}

static void clear_buttons(JNIEnv *env, ButtonGroup *group) {
    for (size_t i = 0; i < group->count; ++i) {
        keep(env, &group->items[i].button, NULL);
        free(group->items[i].identifier);
        free(group->items[i].label);
    }
    free(group->items);
    group->items = NULL;
    group->count = 0;
    group->ready = 0;
}

static void clear_reader_views(JNIEnv *env, ReaderViews *views) {
    clear_buttons(env, &views->fixed);
    clear_buttons(env, &views->extra);
    keep(env, &views->fixed.rows, NULL);
    keep(env, &views->extra.rows, NULL);
    keep(env, &views->root, NULL);
    keep(env, &views->heading, NULL);
    keep(env, &views->notice, NULL);
    keep(env, &views->panel, NULL);
    keep(env, &views->body, NULL);
    free(views->heading_text);
    free(views->notice_text);
    views->heading_text = views->notice_text = NULL;
    views->revision = 0;
}

static int same_rows(const ButtonGroup *group, const UiAction *actions, size_t count) {
    if (!group->ready || group->count != count) return 0;
    for (size_t i = 0; i < count; ++i)
        if (group->items[i].new_row != actions[i].new_row ||
                strcmp(group->items[i].identifier, actions[i].identifier)) return 0;
    return 1;
}

/* Retain only the two reader groups. Changing a label (Pause) or selection
 * does not recreate a button. Changing the menu replaces only its own rows. */
static int render_rows(Platform *platform, const UiScreen *screen, jobject parent,
        size_t first, size_t count, ButtonGroup *group) {
    JNIEnv *env = platform->activity->env;
    if (group && same_rows(group, screen->actions + first, count)) {
        for (size_t i = 0; i < count; ++i) {
            RenderedAction *saved = &group->items[i];
            const UiAction *action = &screen->actions[first + i];
            int selected = !strcmp(action->identifier, screen->active);
            if (!strcmp(saved->label, action->label) && selected == saved->selected) continue;
            if (strcmp(saved->label, action->label)) {
                set_text(env, saved->button, action->label);
                free(saved->label);
                saved->label = strdup(action->label);
                if (!saved->label) group->ready = 0;
            }
            style_button(platform, saved->button, screen, action->identifier);
            saved->selected = selected;
        }
        return 0;
    }
    if (group) {
        (*env)->CallVoidMethod(env, parent, method(env, parent, "removeAllViews", "()V"));
        clear_buttons(env, group);
        group->items = count ? calloc(count, sizeof *group->items) : NULL;
        if (group->items) group->count = count;
        group->ready = !count || group->items;
    }
    jobject row = NULL;
    int columns = 0;
    for (size_t i = 0; i < count; ++i) {
        const UiAction *action = &screen->actions[first + i];
        if (!row || columns == 3 || action->new_row) {
            if (row) (*env)->DeleteLocalRef(env, row);
            row = view(platform, "android/widget/LinearLayout");
            add(env, parent, row, -1, -2);
            columns = 0;
        }
        ++columns;
        jobject button = view(platform, "android/widget/Button");
        (*env)->CallVoidMethod(env, button, method(env, button, "setAllCaps", "(Z)V"), JNI_FALSE);
        set_text(env, button, action->label);
        style_button(platform, button, screen, action->identifier);
        jstring tag = android_text(env, action->identifier);
        (*env)->CallVoidMethod(env, button, method(env, button, "setContentDescription",
            "(Ljava/lang/CharSequence;)V"), tag);
        (*env)->CallVoidMethod(env, button, method(env, button, "setTag", "(Ljava/lang/Object;)V"), tag);
        (*env)->CallVoidMethod(env, button, method(env, button, "setOnClickListener",
            "(Landroid/view/View$OnClickListener;)V"), platform->listener);
        add_button(env, row, button, screen, first + i);
        if (group && group->items) {
            RenderedAction *saved = &group->items[i];
            keep(env, &saved->button, button);
            saved->identifier = strdup(action->identifier);
            saved->label = strdup(action->label);
            saved->selected = !strcmp(action->identifier, screen->active);
            saved->new_row = action->new_row;
            if (!saved->identifier || !saved->label || !saved->button) group->ready = 0;
        }
        (*env)->DeleteLocalRef(env, tag);
        (*env)->DeleteLocalRef(env, button);
    }
    if (row) (*env)->DeleteLocalRef(env, row);
    return 1;
}

static void update_label(JNIEnv *env, jobject label, char **previous, const char *text) {
    if (*previous && !strcmp(*previous, text)) return;
    set_text(env, label, text);
    free(*previous);
    *previous = strdup(text);
}

static void reader_controls(Platform *platform, const UiScreen *screen) {
    ReaderViews *views = &platform->views;
    JNIEnv *env = platform->activity->env;
    update_label(env, views->heading, &views->heading_text, screen->title);
    update_label(env, views->notice, &views->notice_text, screen->notice);
    size_t fixed = screen->fixed_action_count, extra = screen->action_count - fixed;
    render_rows(platform, screen, views->fixed.rows, 0, fixed, &views->fixed);
    if (render_rows(platform, screen, views->extra.rows, fixed, extra, &views->extra))
        (*env)->CallVoidMethod(env, views->panel, method(env, views->panel, "scrollTo", "(II)V"), 0, 0);
    (*env)->CallVoidMethod(env, views->panel, method(env, views->panel, "setVisibility", "(I)V"),
        extra ? 0 : 8); /* View.VISIBLE or GONE */
}

static int cacheable(const UiScreen *screen) {
    return screen->chart_revision > 0 && screen->separate_panel && screen->keep_screen_on &&
        screen->fixed_action_count && !screen->editable && !screen->title_only &&
        screen->title && screen->notice && *screen->notice && !screen->frets;
}

int platform_has_chart(Platform *platform, const UiScreen *screen) {
    return cacheable(screen) && platform->views.revision == screen->chart_revision;
}

static void set_chart_text(JNIEnv *env, jobject body, const UiScreen *screen) {
    if (!screen->span_count) { set_text(env, body, screen->body); return; }
    jclass span_type = (*env)->FindClass(env, "android/text/SpannableString");
    jstring source = android_text(env, screen->body);
    jobject styled = (*env)->NewObject(env, span_type,
        (*env)->GetMethodID(env, span_type, "<init>", "(Ljava/lang/CharSequence;)V"), source);
    jclass colour_type = (*env)->FindClass(env, "android/text/style/ForegroundColorSpan");
    jmethodID colour_init = (*env)->GetMethodID(env, colour_type, "<init>", "(I)V");
    jmethodID set_span = (*env)->GetMethodID(env, span_type, "setSpan", "(Ljava/lang/Object;III)V");
    for (size_t index = 0; index < screen->span_count; ++index) {
        jobject colour = (*env)->NewObject(env, colour_type, colour_init, (jint)CHARCOAL_SECONDARY);
        (*env)->CallVoidMethod(env, styled, set_span, colour, screen->spans[index].beginning,
            screen->spans[index].ending, 33);
        (*env)->DeleteLocalRef(env, colour);
    }
    (*env)->CallVoidMethod(env, body, method(env, body, "setText", "(Ljava/lang/CharSequence;)V"), styled);
    (*env)->CallVoidMethod(env, body, method(env, body, "setTextColor", "(I)V"), (jint)CHARCOAL_TEXT);
}

void platform_present(Platform *platform, const UiScreen *screen) {
    uint64_t present_started = monotonic_millis();
    platform->scroll_pending = 0;
    platform->scroll_observed = 0;
    JNIEnv *env = platform->activity->env;
    (*env)->PushLocalFrame(env, 64);
    ReaderViews *views = &platform->views;
    int retain = cacheable(screen);
    int reuse_tree = retain && views->revision > 0;
    int reuse_chart = platform_has_chart(platform, screen);
    size_t body_bytes = reuse_chart ? views->body_bytes : strlen(screen->body ? screen->body : "");
    if (reuse_tree) {
        reader_controls(platform, screen);
        if (views->text_size != screen->text_size)
            (*env)->CallVoidMethod(env, views->body, method(env, views->body, "setTextSize", "(F)V"),
                (jfloat)screen->text_size);
        if (!reuse_chart) set_chart_text(env, views->body, screen);
        goto presented;
    }
    clear_reader_views(env, views);
    if (!screen->editable && platform->title_entry) {
        /* Dismiss the form's keyboard while its window token is still attached.
         * Replacing the EditText alone can leave the reader's viewport covered. */
        jobject token = (*env)->CallObjectMethod(env, platform->title_entry,
            method(env, platform->title_entry, "getWindowToken", "()Landroid/os/IBinder;"));
        jobject input = (*env)->CallObjectMethod(env, platform->activity->clazz,
            method(env, platform->activity->clazz, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;"),
            android_text(env, "input_method"));
        if (token && input) (*env)->CallBooleanMethod(env, input,
            method(env, input, "hideSoftInputFromWindow", "(Landroid/os/IBinder;I)Z"), token, 0);
        report(env, "dismiss form keyboard");
    }
    keep(env, &platform->title_entry, NULL);
    keep(env, &platform->body_entry, NULL);
    keep(env, &platform->scroll_view, NULL);
    jobject root = view(platform, "android/widget/LinearLayout");
    if (screen->keep_screen_on)
        (*env)->CallVoidMethod(env, root, method(env, root, "setKeepScreenOn", "(Z)V"), JNI_TRUE);
    (*env)->CallVoidMethod(env, root, method(env, root, "setBackgroundColor", "(I)V"), (jint)CHARCOAL_BACKGROUND);
    if (screen->fixed_action_count && !screen->editable) {
        /* A selectable chart is focusable in touch mode. Give the reader root
         * initial focus so ScrollView does not scroll to that child and replace
         * the saved viewport while Android is attaching the window. */
        (*env)->CallVoidMethod(env, root, method(env, root, "setFocusableInTouchMode", "(Z)V"), JNI_TRUE);
    }
    (*env)->CallVoidMethod(env, root, method(env, root, "setOrientation", "(I)V"), 1);
    (*env)->CallVoidMethod(env, root, method(env, root, "setPadding", "(IIII)V"), 12, 10, 12, 10);
    (*env)->CallVoidMethod(env, root, method(env, root, "setFitsSystemWindows", "(Z)V"), JNI_TRUE);
    jobject heading = view(platform, "android/widget/TextView");
    if (retain) keep(env, &views->heading, heading);
    else set_text(env, heading, screen->title);
    if (screen->separate_panel)
        (*env)->CallVoidMethod(env, heading, method(env, heading, "setMaxLines", "(I)V"), 2);
    (*env)->CallVoidMethod(env, heading, method(env, heading, "setTextSize", "(F)V"), 22.0f);
    add(env, root, heading, -1, -2);
    if (screen->notice && *screen->notice) {
        jobject notice = view(platform, "android/widget/TextView");
        if (retain) keep(env, &views->notice, notice);
        else set_text(env, notice, screen->notice);
        add(env, root, notice, -1, -2);
    }
    jobject scroll = view(platform, "android/widget/ScrollView");
    jobject content = view(platform, "android/widget/LinearLayout");
    (*env)->CallVoidMethod(env, content, method(env, content, "setOrientation", "(I)V"), 1);
    /* A menu must open at its first row even halfway down a song. Only the
     * chart ScrollView is ever sampled for saved position or autoscroll. */
    size_t fixed = screen->fixed_action_count;
    jobject extra = content, panel = NULL;
    if (screen->separate_panel) {
        panel = view(platform, "android/widget/ScrollView");
        extra = view(platform, "android/widget/LinearLayout");
        (*env)->CallVoidMethod(env, extra, method(env, extra, "setOrientation", "(I)V"), 1);
        (*env)->CallVoidMethod(env, panel, method(env, panel, "addView", "(Landroid/view/View;)V"), extra);
    }
    if (retain) {
        jobject controls = view(platform, "android/widget/LinearLayout");
        (*env)->CallVoidMethod(env, controls, method(env, controls, "setOrientation", "(I)V"), 1);
        add(env, root, controls, -1, -2);
        keep(env, &views->root, root);
        keep(env, &views->fixed.rows, controls);
        keep(env, &views->extra.rows, extra);
        keep(env, &views->panel, panel);
        reader_controls(platform, screen);
    } else {
        render_rows(platform, screen, root, 0, fixed, NULL);
        render_rows(platform, screen, extra, fixed, screen->action_count - fixed, NULL);
    }
    if (panel && (retain || screen->action_count > fixed)) add(env, root, panel, -1, -2);
    if (screen->editable) {
        jobject title = view(platform, "android/widget/EditText");
        set_text(env, title, screen->edit_title);
        set_hint(env, title, screen->title_hint);
        (*env)->CallVoidMethod(env, title, method(env, title, "setSingleLine", "(Z)V"), JNI_TRUE);
        add(env, content, title, -1, -2);
        keep(env, &platform->title_entry, title);
    }
    if (screen->frets) {
        jobject diagram = diagram_image(platform, screen);
        if (diagram) add(env, content, diagram, -1, 230);
    }
    jobject body = view(platform, screen->editable ? "android/widget/EditText" : "android/widget/TextView");
    (*env)->CallVoidMethod(env, body, method(env, body, "setTextSize", "(F)V"), (jfloat)screen->text_size);
    jclass typeface_type = (*env)->FindClass(env, "android/graphics/Typeface");
    jobject monospace = (*env)->GetStaticObjectField(env, typeface_type,
        (*env)->GetStaticFieldID(env, typeface_type, "MONOSPACE", "Landroid/graphics/Typeface;"));
    (*env)->CallVoidMethod(env, body, method(env, body, "setTypeface", "(Landroid/graphics/Typeface;)V"), monospace);
    if (screen->editable) {
        set_text(env, body, screen->body);
        set_hint(env, body, screen->body_hint);
        if (!screen->title_only) keep(env, &platform->body_entry, body);
    }
    else {
        (*env)->CallVoidMethod(env, body, method(env, body, "setTextIsSelectable", "(Z)V"), JNI_TRUE);
        set_chart_text(env, body, screen);
        if (retain) keep(env, &views->body, body);
    }
    if (!screen->title_only) add(env, content, body, -1, -2);
    (*env)->CallVoidMethod(env, scroll, method(env, scroll, "addView", "(Landroid/view/View;)V"), content);
    add(env, root, scroll, -1, -1);
    keep(env, &platform->scroll_view, scroll);
    (*env)->CallVoidMethod(env, platform->activity->clazz,
        method(env, platform->activity->clazz, "setContentView", "(Landroid/view/View;)V"), root);
    if (screen->fixed_action_count && !screen->editable)
        (*env)->CallBooleanMethod(env, root, method(env, root, "requestFocus", "()Z"));
presented:
    if ((*env)->ExceptionCheck(env)) clear_reader_views(env, views);
    else if (retain) {
        views->revision = screen->chart_revision;
        views->body_bytes = body_bytes;
        views->text_size = screen->text_size;
    }
    report(env, "present platform Views");
    __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "VIEW_PRESENT elapsed_ms=%llu actions=%zu spans=%zu text_bytes=%zu tree_reused=%d chart_reused=%d",
        (unsigned long long)(monotonic_millis() - present_started),
        screen->action_count, screen->span_count, body_bytes, reuse_tree, reuse_chart);
    (*env)->PopLocalFrame(env, NULL);
}

void platform_scroll(Platform *platform, int position) {
    if (!platform->scroll_view) return;
    JNIEnv *env = platform->activity->env;
    platform->requested_scroll = position;
    /* An updated notice or panel may alter the chart's available height
     * while the reused ScrollView itself still has the old measurements. */
    if ((platform->views.root && (*env)->CallBooleanMethod(env, platform->views.root,
            method(env, platform->views.root, "isLayoutRequested", "()Z"))) ||
            !(*env)->CallBooleanMethod(env, platform->scroll_view,
            method(env, platform->scroll_view, "isLaidOut", "()Z")) ||
            (*env)->CallBooleanMethod(env, platform->scroll_view,
            method(env, platform->scroll_view, "isLayoutRequested", "()Z"))) {
        platform->scroll_pending = 1;
        report(env, "wait for reader layout");
        return;
    }
    jobject content = (*env)->CallObjectMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getChildAt", "(I)Landroid/view/View;"), 0);
    if (!content) { platform->scroll_pending = 1; return; }
    int content_height = (*env)->CallIntMethod(env, content, method(env, content, "getHeight", "()I"));
    int viewport_height = (*env)->CallIntMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getHeight", "()I"));
    int padding = (*env)->CallIntMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getPaddingTop", "()I")) +
        (*env)->CallIntMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getPaddingBottom", "()I"));
    int content_pending = (*env)->CallBooleanMethod(env, content, method(env, content, "isLayoutRequested", "()Z"));
    (*env)->DeleteLocalRef(env, content);
    if (content_pending || content_height <= 0 || viewport_height <= 0) {
        platform->scroll_pending = 1;
        return;
    }
    int maximum = content_height - (viewport_height - padding);
    if (maximum < 0) maximum = 0;
    int desired = position < 0 ? 0 : position > maximum ? maximum : position;
    (*env)->CallVoidMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "scrollTo", "(II)V"), 0, desired);
    int actual = (*env)->CallIntMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getScrollY", "()I"));
    platform->scroll_pending = actual != desired;
    platform->requested_scroll = desired;
    if (!platform->scroll_pending && !platform->scroll_observed) {
        __android_log_print(ANDROID_LOG_INFO, "ChordReader",
            "SCROLL_POSITION_APPLIED desired=%d actual=%d", desired, actual);
        platform->scroll_observed = 1;
    }
    report(env, "scroll");
}
int platform_scroll_position(Platform *platform) {
    if (!platform->scroll_view) return 0;
    if (platform->scroll_pending) return platform->requested_scroll;
    JNIEnv *env = platform->activity->env;
    return (*env)->CallIntMethod(env, platform->scroll_view,
        method(env, platform->scroll_view, "getScrollY", "()I"));
}
static void clicked(JNIEnv *env, jobject listener, jobject button) {
    (void)listener;
    jobject context = (*env)->CallObjectMethod(env, button,
        method(env, button, "getContext", "()Landroid/content/Context;"));
    Platform *platform = activities;
    while (platform && !(*env)->IsSameObject(env, context, platform->activity->clazz)) platform = platform->next;
    (*env)->DeleteLocalRef(env, context);
    if (!platform || !platform->reader) return;
    jstring tag = (*env)->CallObjectMethod(env, button, method(env, button, "getTag", "()Ljava/lang/Object;"));
    char *identifier = native_text(env, tag);
    char *title = entry_text(env, platform->title_entry);
    char *body = entry_text(env, platform->body_entry);
    if (identifier && title && body) reader_event(platform->reader, identifier, title, body);
    free(identifier); free(title); free(body);
    (*env)->DeleteLocalRef(env, tag);
    report(env, "native click callback");
}

static char *read_asset_bytes(AAssetManager *manager, const char *name, size_t *size) {
    AAsset *asset = AAssetManager_open(manager, name, AASSET_MODE_BUFFER);
    if (!asset) return NULL;
    off_t length = AAsset_getLength(asset);
    char *result = length < 0 ? NULL : malloc((size_t)length + 1);
    if (result) {
        int received = AAsset_read(asset, result, (size_t)length);
        if (received != length) { free(result); result = NULL; }
        else { result[length] = 0; if (size) *size = (size_t)length; }
    }
    AAsset_close(asset);
    return result;
}
char *platform_asset(Platform *platform, const char *name, size_t *size) {
    return read_asset_bytes(platform->activity->assetManager, name, size);
}
static char *private_path(Platform *platform, const char *name) {
    if (!*name || strchr(name, '/') || strchr(name, '\\') || strstr(name, "..")) return NULL;
    char *result = NULL;
    if (asprintf(&result, "%s/%s", platform->activity->internalDataPath, name) < 0) return NULL;
    return result;
}
/* Only these references and owned paths cross the load boundary. An
 * ANativeActivity and its JNIEnv may disappear before a worker runs. */
typedef struct {
    jobject parent, assets;
    char *path, *temporary, *optimized;
} DexInputs;
static void drop_inputs(JNIEnv *env, DexInputs *input) {
    if (!input) return;
    if (input->parent) (*env)->DeleteGlobalRef(env, input->parent);
    if (input->assets) (*env)->DeleteGlobalRef(env, input->assets);
    free(input->path); free(input->temporary); free(input->optimized);
    free(input);
}
static DexInputs *capture_inputs(Platform *platform) {
    JNIEnv *env = platform->activity->env;
    jobject activity = platform->activity->clazz;
    DexInputs *input = calloc(1, sizeof *input);
    if (!input) return NULL;
    if ((*env)->PushLocalFrame(env, 8) < 0) {
        report(env, "prepare DEX inputs");
        free(input); return NULL;
    }
    jmethodID get_loader = method(env, activity, "getClassLoader", "()Ljava/lang/ClassLoader;");
    jobject parent = get_loader ? (*env)->CallObjectMethod(env, activity, get_loader) : NULL;
    if (parent && !(*env)->ExceptionCheck(env)) input->parent = (*env)->NewGlobalRef(env, parent);
    if (input->parent) {
        jmethodID get_assets = method(env, activity, "getAssets", "()Landroid/content/res/AssetManager;");
        jobject assets = get_assets ? (*env)->CallObjectMethod(env, activity, get_assets) : NULL;
        if (assets && !(*env)->ExceptionCheck(env)) input->assets = (*env)->NewGlobalRef(env, assets);
    }
    report(env, "retain application loader and assets");
    (*env)->PopLocalFrame(env, NULL);
    input->path = private_path(platform, "idric-core.dex");
    input->temporary = private_path(platform, "idric-core.XXXXXX");
    input->optimized = private_path(platform, "idric-optimized");
    if (input->parent && input->assets && input->path && input->temporary && input->optimized)
        return input;
    drop_inputs(env, input);
    return NULL;
}
/* A failed lookup can leave a pending JNI exception. Stop immediately
 * and let load_core report it before doing anything else on that thread. */
static void resolve_core(JNIEnv *env, DexInputs *input, ManagedCore *core) {
    jclass loader_type = (*env)->FindClass(env, "dalvik/system/DexClassLoader");
    if (!loader_type) return;
    jmethodID create = (*env)->GetMethodID(env, loader_type, "<init>",
        "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/ClassLoader;)V");
    if (!create) return;
    jmethodID load = (*env)->GetMethodID(env, loader_type, "loadClass",
        "(Ljava/lang/String;)Ljava/lang/Class;");
    if (!load) return;
    jstring path = android_text(env, input->path);
    if (!path) return;
    jstring optimized = android_text(env, input->optimized);
    if (!optimized) return;
    jobject loader = (*env)->NewObject(env, loader_type, create, path, optimized, NULL, input->parent);
    if (!loader || (*env)->ExceptionCheck(env)) return;
    jstring name = android_text(env, "Idric.Generated");
    if (!name) return;
    jclass generated = (*env)->CallObjectMethod(env, loader, load, name);
    if (!generated || (*env)->ExceptionCheck(env)) return;
    core->pitch_up = (*env)->GetStaticMethodID(env, generated, "pitch_up", "(I)I");
    if (!core->pitch_up) return;
    core->pitch_down = (*env)->GetStaticMethodID(env, generated, "pitch_down", "(I)I");
    if (!core->pitch_down) return;
    core->accidental_symbol = (*env)->GetStaticMethodID(env, generated, "accidental_symbol",
        "(Ljava/lang/String;)Ljava/lang/String;");
    if (!core->accidental_symbol) return;
    core->application_request = (*env)->GetStaticMethodID(env, generated, "application_request",
        "(Ljava/lang/String;)Ljava/lang/String;");
    if (core->application_request) core->idric_class = (*env)->NewGlobalRef(env, generated);
}
static int load_core(JNIEnv *env, DexInputs *input, ManagedCore *core) {
    uint64_t started = monotonic_millis();
    AAssetManager *manager = AAssetManager_fromJava(env, input->assets);
    if (!manager) { report(env, "access packaged DEX"); return 0; }
    size_t length = 0;
    char *bytes = read_asset_bytes(manager, "chordreader-pitch.dex", &length);
    if (!bytes || length < 112 || memcmp(bytes, "dex\n035", 7)) { free(bytes); return 0; }
    char *path = input->path, *temporary = input->temporary, *optimized = input->optimized;
    int reused = cached_idric_dex_matches(path, bytes, length);
    int passed = reused;
    if (!reused) {
        int descriptor = mkstemp(temporary);
        /* Android 14 requires the file to be read-only *before* writing.
         * Keep the existing atomic replacement and durability guarantees. */
        passed = descriptor >= 0 && !fchmod(descriptor, 0400);
        size_t written = 0;
        while (passed && written < length) {
            ssize_t amount = write(descriptor, bytes + written, length - written);
            if (amount < 0 && errno == EINTR) continue;
            if (amount <= 0) passed = 0; else written += (size_t)amount;
        }
        if (descriptor >= 0) {
            if (fsync(descriptor)) passed = 0;
            if (close(descriptor)) passed = 0;
        }
        if (passed && rename(temporary, path)) passed = 0;
        if (!passed) unlink(temporary);
    }
    free(bytes);
    if (mkdir(optimized, 0700) && errno != EEXIST) passed = 0;
    uint64_t staged = monotonic_millis();
    if ((*env)->PushLocalFrame(env, 16) < 0) { report(env, "prepare DEX loader"); return 0; }
    if (passed) resolve_core(env, input, core);
    report(env, "load checked Idriç DEX operations");
    __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "DEX_LOAD cache=%s stage_ms=%llu class_ms=%llu bytes=%zu success=%d",
        reused ? "hit" : "miss",
        (unsigned long long)(staged - started),
        (unsigned long long)(monotonic_millis() - staged),
        length, core->idric_class != NULL);
    (*env)->PopLocalFrame(env, NULL);
    return core->idric_class != NULL;
}
int platform_load_idric(Platform *platform) {
    if (platform->core.idric_class) return 1;
    JNIEnv *env = platform->activity->env;
    DexInputs *input = capture_inputs(platform);
    int ok = input && load_core(env, input, &platform->core);
    drop_inputs(env, input);
    return ok;
}
int platform_pitch_step(Platform *platform, int pitch, int direction) {
    if (!platform->core.idric_class) return -1;
    JNIEnv *env = platform->activity->env;
    int index = direction > 0 ? 0 : 1;
    int result = (*env)->CallStaticIntMethod(env, platform->core.idric_class,
        direction > 0 ? platform->core.pitch_up : platform->core.pitch_down, pitch);
    if ((*env)->ExceptionCheck(env)) { report(env, "execute Idriç pitch step"); return -1; }
    if (!platform->core_calls[index]++) __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "IDRIC_CORE_EXECUTED operation=%s", direction > 0 ? "pitch_up" : "pitch_down");
    return result;
}
char *platform_accidental_symbol(Platform *platform, const char *source) {
    if (!platform->core.idric_class) return NULL;
    JNIEnv *env = platform->activity->env;
    jstring input = android_text(env, source);
    jstring output = (*env)->CallStaticObjectMethod(env, platform->core.idric_class, platform->core.accidental_symbol, input);
    char *result = NULL;
    if (!(*env)->ExceptionCheck(env)) result = native_text(env, output);
    report(env, "execute Idriç accidental normalisation");
    (*env)->DeleteLocalRef(env, input);
    if (output) (*env)->DeleteLocalRef(env, output);
    if (result && !platform->core_calls[2]++) __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "IDRIC_CORE_EXECUTED operation=accidental_symbol");
    return result;
}
static char *call_application(JNIEnv *env, jclass core, jmethodID request, const char *source) {
    uint64_t request_began = monotonic_millis();
    jstring input = android_text(env, source);
    if (!input || (*env)->ExceptionCheck(env)) {
        report(env, "prepare checked application request");
        if (input) (*env)->DeleteLocalRef(env, input);
        return NULL;
    }
    jstring output = (*env)->CallStaticObjectMethod(env, core, request, input);
    char *result = NULL;
    if (!(*env)->ExceptionCheck(env) && output) result = native_text(env, output);
    report(env, "execute checked application request");
    (*env)->DeleteLocalRef(env, input);
    if (output) (*env)->DeleteLocalRef(env, output);
    uint64_t request_elapsed = monotonic_millis() - request_began;
    /* A running autoscroll clocks this call every 20 ms. Tracing each short
     * tick would itself add UI-thread load and obscure the stalls we seek. */
    if (source[0] != 'e' || request_elapsed >= 16)
        __android_log_print(ANDROID_LOG_INFO, "ChordReader",
            "IDRIC_REQUEST code=%c elapsed_ms=%llu input_bytes=%zu output_bytes=%zu success=%d",
            source[0] ? source[0] : '?',
            (unsigned long long)request_elapsed,
            strlen(source), result ? strlen(result) : 0, result != NULL);
    return result;
}
/* Only the activity thread touches the per-platform counters. */
static void record_application_call(Platform *platform, unsigned char command) {
    ++platform->core_calls[3];
    if (!platform->application_commands[command]++)
        __android_log_print(ANDROID_LOG_INFO, "ChordReader", "IDRIC_APPLICATION_EXECUTED command=%c", command);
}
char *platform_application_request(Platform *platform, const char *source) {
    if (!platform->core.idric_class) return NULL;
    char *result = call_application(platform->activity->env, platform->core.idric_class,
        platform->core.application_request, source);
    if (result) record_application_call(platform, (unsigned char)source[0]);
    return result;
}

/* Wake the activity looper as soon as a job completes. A detached worker
 * can outlive its activity, so it owns a duplicate, never a borrowed fd.
 * The periodic timer still covers descriptor exhaustion and write errors. */
static int worker_signal(Platform *platform) {
    return platform->completion < 0 ? -1 : fcntl(platform->completion, F_DUPFD_CLOEXEC, 0);
}
static void notify_completion(int descriptor) {
    if (descriptor < 0) return;
    uint64_t one = 1;
    while (write(descriptor, &one, sizeof one) < 0 && errno == EINTR) {}
}

/* A slow check may outlive the activity. The detached worker owns a copy of
 * the request and never dereferences the activity, Platform or Lua state. */
struct CheckedRequest {
    JavaVM *vm;
    _Atomic(jclass) core;
    _Atomic(DexInputs *) inputs;
    ManagedCore loaded;
    int initial;
    jmethodID method;
    char *source, *reply;
    int completion;
    atomic_int references, done;
};
static void release_check(JNIEnv *env, CheckedRequest *check) {
    if (atomic_fetch_sub(&check->references, 1) == 1) {
        /* Only an attached worker can have produced this reference.
         * A cancelled Activity never has to join the worker. */
        if (check->loaded.idric_class) (*env)->DeleteGlobalRef(env, check->loaded.idric_class);
        if (check->completion >= 0) close(check->completion);
        free(check->source);
        free(check->reply);
        free(check);
    }
}
static void *check_worker(void *data) {
    CheckedRequest *check = data;
    JNIEnv *env = NULL;
    JavaVM *vm = check->vm;
    int attached = (*vm)->AttachCurrentThread(vm, &env, NULL) == JNI_OK;
    if (attached) {
        DexInputs *inputs = atomic_exchange(&check->inputs, NULL);
        if (inputs) {
            /* Run the first real request here too. No round trip through
             * a busy window thread between loading and recognition. */
            int ok = load_core(env, inputs, &check->loaded);
            drop_inputs(env, inputs);
            if (ok) check->reply = call_application(env, check->loaded.idric_class,
                check->loaded.application_request, check->source);
        } else {
            jclass core = atomic_exchange(&check->core, NULL);
            if (core) {
                check->reply = call_application(env, core, check->method, check->source);
                (*env)->DeleteGlobalRef(env, core);
            }
        }
    }
    atomic_store(&check->done, 1);
    notify_completion(check->completion);
    release_check(env, check);
    if (attached) (*vm)->DetachCurrentThread(vm);
    return NULL;
}
void platform_discard_request(Platform *platform, CheckedRequest *check) {
    if (!check) return;
    /* Before worker attachment (or if it failed), cleanup belongs to this
     * thread. Otherwise the worker already owns the global reference. */
    JNIEnv *env = platform->activity->env;
    drop_inputs(env, atomic_exchange(&check->inputs, NULL));
    jclass core = atomic_exchange(&check->core, NULL);
    if (core) (*env)->DeleteGlobalRef(env, core);
    release_check(env, check);
}
CheckedRequest *platform_request_async(Platform *platform, const char *source) {
    if (platform->load_failed || platform->timer < 0) return NULL;
    CheckedRequest *check = calloc(1, sizeof *check);
    if (!check) return NULL;
    check->source = strdup(source);
    if (!check->source) { free(check); return NULL; }
    check->vm = platform->activity->vm;
    check->method = platform->core.application_request;
    JNIEnv *env = platform->activity->env;
    check->initial = !platform->core.idric_class;
    DexInputs *inputs = check->initial ? capture_inputs(platform) : NULL;
    jclass core = check->initial ? NULL : (*env)->NewGlobalRef(env, platform->core.idric_class);
    if (!core && !inputs) {
        report(env, "retain checked application inputs");
        free(check->source); free(check); return NULL;
    }
    atomic_init(&check->inputs, inputs);
    atomic_init(&check->core, core);
    atomic_init(&check->done, 0);
    atomic_init(&check->references, 2);
    check->completion = worker_signal(platform);
    pthread_t worker;
    if (pthread_create(&worker, NULL, check_worker, check)) {
        release_check(env, check);
        platform_discard_request(platform, check);
        return NULL;
    }
    pthread_detach(worker);
    return check;
}
const char *platform_poll_request(Platform *platform, CheckedRequest *check) {
    if (!check || !atomic_load(&check->done)) return NULL;
    if (check->initial) {
        if (!check->loaded.idric_class) {
            platform->load_failed = 1;
            return "0The checked Idriç DEX payload could not be loaded";
        }
        platform->core = check->loaded;
        check->loaded.idric_class = NULL;
        check->initial = 0;
    }
    if (!check->reply) return "0The songbook check failed. No changes were saved.";
    record_application_call(platform, (unsigned char)check->source[0]);
    return check->reply;
}
int platform_library_matches(Platform *platform, const char *expected, size_t size) {
    char *path = private_path(platform, "library.txt");
    if (!path) return 0;
    FILE *file = fopen(path, "rb");
    free(path);
    if (!file) return 0;
    int matches = library_matches_stream(file, expected, size);
    return fclose(file) == 0 && matches;
}

char *platform_read(Platform *platform, const char *name) {
    errno = 0;
    char *path = private_path(platform, name);
    if (!path) { errno = EINVAL; return NULL; }
    FILE *file = fopen(path, "rb"); free(path);
    if (!file) return NULL;
    if (fseek(file, 0, SEEK_END)) { int problem = errno ? errno : EIO; fclose(file); errno = problem; return NULL; }
    long size = ftell(file);
    if (size < 0 || fseek(file, 0, SEEK_SET)) { int problem = errno ? errno : EIO; fclose(file); errno = problem; return NULL; }
    char *result = malloc((size_t)size + 1);
    if (result && fread(result, 1, (size_t)size, file) == (size_t)size) {
        if (memchr(result, 0, (size_t)size)) { free(result); result = NULL; errno = EILSEQ; }
        else result[size] = 0;
    }
    else { free(result); result = NULL; }
    int problem = result ? 0 : (errno ? errno : EIO);
    fclose(file);
    errno = problem;
    return result;
}
static int write_and_sync(FILE *file, const char *text, size_t size, atomic_int *cancelled) {
    if (!file) return 0;
    size_t offset = 0;
    while (offset < size && !(cancelled && atomic_load(cancelled))) {
        size_t amount = size - offset;
        if (amount > 65536) amount = 65536;
        if (fwrite(text + offset, 1, amount, file) != amount) break;
        offset += amount;
    }
    int passed = offset == size && !(cancelled && atomic_load(cancelled)) &&
        !fflush(file) && !fsync(fileno(file));
    if (fclose(file)) passed = 0;
    return passed;
}
static void log_private_write(const char *name, size_t size, uint64_t write_began, int passed) {
    __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "PRIVATE_WRITE file=%s bytes=%zu elapsed_ms=%llu success=%d", name, size,
        (unsigned long long)(monotonic_millis() - write_began), passed);
}
int platform_write(Platform *platform, const char *name, const char *text, size_t size) {
    uint64_t write_began = monotonic_millis();
    char *path = private_path(platform, name), *temporary = NULL;
    if (!path || asprintf(&temporary, "%s.new", path) < 0) { free(path); return 0; }
    int passed = write_and_sync(fopen(temporary, "wb"), text, size, NULL);
    if (passed && rename(temporary, path)) passed = 0;
    if (!passed) unlink(temporary);
    free(path); free(temporary);
    log_private_write(name, size, write_began, passed);
    return passed;
}

/* The worker owns a copy of the bytes and may write only its unique, private
 * temporary file. The activity can withdraw permission at any time without
 * waiting for disk I/O. Only finish_library(true) can publish the result. */
typedef struct LibraryStage {
    char *path, *temporary, *bytes;
    size_t size;
    uint64_t began;
    struct stat previous, prepared;
    int existed, created, completion;
    atomic_int references, cancelled, status;
} LibraryStage;
static void release_stage(LibraryStage *stage) {
    if (atomic_fetch_sub(&stage->references, 1) != 1) return;
    if (stage->completion >= 0) close(stage->completion);
    if (stage->created) unlink(stage->temporary);
    free(stage->path); free(stage->temporary); free(stage->bytes); free(stage);
}
static void *stage_worker(void *data) {
    LibraryStage *stage = data;
    int ready = 0;
    int fd = atomic_load(&stage->cancelled) ? -1 : mkstemp(stage->temporary);
    if (fd >= 0) {
        stage->created = 1;
        FILE *file = fdopen(fd, "wb");
        if (!file) close(fd);
        else if (write_and_sync(file, stage->bytes, stage->size, &stage->cancelled) &&
                !lstat(stage->temporary, &stage->prepared) && S_ISREG(stage->prepared.st_mode) &&
                (uint64_t)stage->prepared.st_size == stage->size) ready = 1;
    }
    free(stage->bytes); stage->bytes = NULL;
    atomic_store(&stage->status, ready);
    notify_completion(stage->completion);
    release_stage(stage);
    return NULL;
}
int platform_stage_library(Platform *platform, const char *bytes, size_t size) {
    if (!platform->alive || platform->timer < 0 || platform->library_stage ||
        !bytes || !size || memchr(bytes, 0, size)) return 0;
    LibraryStage *stage = calloc(1, sizeof *stage);
    if (!stage) return 0;
    stage->completion = worker_signal(platform);
    stage->began = monotonic_millis();
    atomic_init(&stage->references, 1);
    atomic_init(&stage->cancelled, 0);
    atomic_init(&stage->status, -1);
    stage->path = private_path(platform, "library.txt");
    stage->temporary = private_path(platform, "library-stage.XXXXXX");
    stage->bytes = malloc(size);
    if (!stage->path || !stage->temporary || !stage->bytes) goto failed;
    stage->existed = !lstat(stage->path, &stage->previous);
    if (stage->existed ? !S_ISREG(stage->previous.st_mode) : errno != ENOENT) goto failed;
    memcpy(stage->bytes, bytes, size);
    stage->size = size;
    atomic_fetch_add(&stage->references, 1);
    pthread_t worker;
    if (pthread_create(&worker, NULL, stage_worker, stage)) {
        release_stage(stage);
        goto failed;
    }
    pthread_detach(worker);
    platform->library_stage = stage;
    return 1;
failed:
    release_stage(stage);
    return 0;
}
int platform_poll_library(Platform *platform) {
    LibraryStage *stage = platform->library_stage;
    return stage ? atomic_load(&stage->status) : 0;
}
static int same_private_file(const char *path, int existed, const struct stat *expected) {
    struct stat current;
    if (lstat(path, &current)) return !existed && errno == ENOENT;
    return existed && S_ISREG(current.st_mode) && current.st_dev == expected->st_dev &&
        current.st_ino == expected->st_ino && current.st_size == expected->st_size &&
        current.st_mtim.tv_sec == expected->st_mtim.tv_sec && current.st_mtim.tv_nsec == expected->st_mtim.tv_nsec &&
        current.st_ctim.tv_sec == expected->st_ctim.tv_sec && current.st_ctim.tv_nsec == expected->st_ctim.tv_nsec;
}
int platform_finish_library(Platform *platform, int commit) {
    LibraryStage *stage = platform->library_stage;
    if (!stage) return 0;
    platform->library_stage = NULL;
    int passed = 0;
    if (commit && platform->alive && atomic_load(&stage->status) == 1 &&
        same_private_file(stage->temporary, 1, &stage->prepared) &&
        same_private_file(stage->path, stage->existed, &stage->previous) &&
        !rename(stage->temporary, stage->path)) {
        stage->created = 0;
        passed = 1;
    } else atomic_store(&stage->cancelled, 1);
    if (commit) log_private_write("library.txt", stage->size, stage->began, passed);
    release_stage(stage);
    return passed;
}

static jobject new_intent(JNIEnv *env, const char *action) {
    jclass type = (*env)->FindClass(env, "android/content/Intent");
    jstring name = android_text(env, action);
    jobject intent = (*env)->NewObject(env, type,
        (*env)->GetMethodID(env, type, "<init>", "(Ljava/lang/String;)V"), name);
    (*env)->DeleteLocalRef(env, name); (*env)->DeleteLocalRef(env, type);
    return intent;
}
static int choose_document(Platform *platform, const char *action, const char *title, int request) {
    JNIEnv *env = platform->activity->env;
    (*env)->PushLocalFrame(env, 16);
    jobject intent = new_intent(env, action);
    size_t title_size = title ? strlen(title) : 0;
    const char *mime = request == 4102 ? "text/plain" : "*/*";
    if (request == 4102 && title_size >= 3 && !strcmp(title + title_size - 3, ".pl"))
        mime = "application/octet-stream"; /* DocumentsUI must not append .txt to legacy setlists. */
    (*env)->CallObjectMethod(env, intent, method(env, intent, "setType", "(Ljava/lang/String;)Landroid/content/Intent;"),
        android_text(env, mime));
    (*env)->CallObjectMethod(env, intent, method(env, intent, "addCategory", "(Ljava/lang/String;)Landroid/content/Intent;"),
        android_text(env, "android.intent.category.OPENABLE"));
    if (request == 4101) (*env)->CallObjectMethod(env, intent, method(env, intent, "putExtra",
        "(Ljava/lang/String;Z)Landroid/content/Intent;"),
        android_text(env, "android.intent.extra.ALLOW_MULTIPLE"), JNI_TRUE);
    if (title) (*env)->CallObjectMethod(env, intent, method(env, intent, "putExtra",
        "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;"),
        android_text(env, "android.intent.extra.TITLE"), android_text(env, title));
    (*env)->CallVoidMethod(env, platform->activity->clazz,
        method(env, platform->activity->clazz, "startActivityForResult", "(Landroid/content/Intent;I)V"), intent, request);
    int passed = !(*env)->ExceptionCheck(env);
    report(env, "open Android document picker");
    (*env)->PopLocalFrame(env, NULL);
    return passed;
}
int platform_choose_file(Platform *platform) {
    if (platform->picker_uris || platform->mailbox[0] < 0) return 0;
    return choose_document(platform, "android.intent.action.OPEN_DOCUMENT", NULL, 4101);
}
int platform_export(Platform *platform, const char *title, const char *source, size_t size) {
    if (platform->pending_export || size > INT32_MAX) return 0;
    platform->pending_export = malloc(size + 1);
    if (!platform->pending_export) return 0;
    memcpy(platform->pending_export, source, size); platform->pending_export_size = size;
    if (!platform_write(platform, "pending-export.txt", source, size)) {
        free(platform->pending_export); platform->pending_export = NULL; return 0;
    }
    if (choose_document(platform, "android.intent.action.CREATE_DOCUMENT", title, 4102)) return 1;
    free(platform->pending_export); platform->pending_export = NULL;
    return 0;
}
void platform_share(Platform *platform, const char *title, const char *source) {
    JNIEnv *env = platform->activity->env;
    (*env)->PushLocalFrame(env, 16);
    jobject intent = new_intent(env, "android.intent.action.SEND");
    jstring mime = android_text(env, "text/plain");
    (*env)->CallObjectMethod(env, intent, method(env, intent, "setType", "(Ljava/lang/String;)Landroid/content/Intent;"), mime);
    jstring key = android_text(env, "android.intent.extra.TEXT"), text = android_text(env, source);
    (*env)->CallObjectMethod(env, intent, method(env, intent, "putExtra",
        "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;"), key, text);
    jclass type = (*env)->FindClass(env, "android/content/Intent");
    jobject chooser = (*env)->CallStaticObjectMethod(env, type,
        (*env)->GetStaticMethodID(env, type, "createChooser",
            "(Landroid/content/Intent;Ljava/lang/CharSequence;)Landroid/content/Intent;"), intent, android_text(env, title));
    (*env)->CallVoidMethod(env, platform->activity->clazz,
        method(env, platform->activity->clazz, "startActivity", "(Landroid/content/Intent;)V"), chooser);
    report(env, "share source text");
    (*env)->PopLocalFrame(env, NULL);
}
/* ChordReader is not a browser. Send an unescaped search request to the
 * selected IB Android package; IB owns the search URL and ICU acquisition.
 * If no IB SEARCH receiver is installed, leave ChordReader visible and report
 * an unavailable route. Never fall through to ACTION_VIEW/another browser. */
static int launch_ib_search(Platform *platform, const char *terms, int pick_chart) {
    if (!terms || !*terms) return 0;
    JNIEnv *env = platform->activity->env;
    (*env)->PushLocalFrame(env, 16);
    jobject intent = new_intent(env, "android.intent.action.SEARCH");
    (*env)->CallObjectMethod(env, intent,
        method(env, intent, "setPackage",
            "(Ljava/lang/String;)Landroid/content/Intent;"),
        android_text(env, "org.isomorphisms.ib.prepaint"));
    (*env)->CallObjectMethod(env, intent,
        method(env, intent, "putExtra",
            "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;"),
        android_text(env, "query"), android_text(env, terms));
    if (pick_chart && !(*env)->ExceptionCheck(env)) {
        (*env)->CallObjectMethod(env, intent,
            method(env, intent, "putExtra",
                "(Ljava/lang/String;Ljava/lang/String;)Landroid/content/Intent;"),
            android_text(env, "org.isomorphisms.ib.pick_chart"), android_text(env, "1"));
    }
    if (!(*env)->ExceptionCheck(env)) {
        /* A fresh for-result Activity carries Android's authenticated caller
         * package. IB refuses referrer extras and unauthenticated warm intents.
         * Ordinary search (4104) ignores completion. Only an explicit chart
         * request (4105) accepts a returned snapshot. */
        (*env)->CallVoidMethod(env, platform->activity->clazz,
            method(env, platform->activity->clazz, "startActivityForResult",
                "(Landroid/content/Intent;I)V"), intent, pick_chart ? (jint)4105 : (jint)4104);
    }
    int accepted = !(*env)->ExceptionCheck(env);
    report(env, "request explicit IB search");
    (*env)->PopLocalFrame(env, NULL);
    return accepted;
}
int platform_search_ib(Platform *platform, const char *terms) {
    return launch_ib_search(platform, terms, 0);
}
int platform_pick_chart(Platform *platform, const char *terms) {
    return launch_ib_search(platform, terms, 1);
}

static void release_platform(Platform *platform) {
    if (atomic_fetch_sub(&platform->references, 1) == 1) {
        close(platform->mailbox[0]); close(platform->mailbox[1]);
        pthread_mutex_destroy(&platform->lifetime);
        free(platform->pending_export);
        free(platform);
    }
}
static void discard_request(FetchRequest *request) {
    Platform *platform = request->platform;
    for (size_t i = 0; i < request->document_count; ++i) {
        free(request->documents[i].title);
        free(request->documents[i].body);
    }
    free(request->documents);
    free(request->url); free(request->ticket); free(request->text); free(request->problem); free(request);
    release_platform(platform);
}
static void release_picker(JNIEnv *env, Platform *platform) {
    keep(env, &platform->picker_uris, NULL);
    keep(env, &platform->picker_resolver, NULL);
}
static void send_live_draft(Platform *platform) {
    JNIEnv *env = platform->activity->env;
    char *title = entry_text(env, platform->title_entry);
    char *body = entry_text(env, platform->body_entry);
    reader_event(platform->reader, "download-draft", title ? title : "", body ? body : "");
    free(title); free(body);
}
static int fetch_finished(int descriptor, int events, void *data) {
    (void)events;
    Platform *platform = data;
    FetchRequest *request;
    while (read(descriptor, &request, sizeof request) == sizeof request) {
        if (platform->reader) {
            JNIEnv *env = platform->activity->env;
            send_live_draft(platform);
            if (request->documents) {
                release_picker(env, platform);
                reader_documents(platform->reader, request->documents, request->document_count);
            } else {
                reader_event(platform->reader, request->problem ? "download_failed" : "downloaded",
                    request->ticket, request->problem ? request->problem : request->text);
            }
        }
        discard_request(request);
    }
    return 1;
}
#define IMPORT_BYTES (16 * 1024 * 1024)
static char *read_stream(JNIEnv *env, jobject stream, size_t *remaining) {
    size_t used = 0, capacity = 8192;
    char *result = malloc(capacity);
    if (!result) return NULL;
    jbyteArray block = (*env)->NewByteArray(env, 8192);
    if (!block) { free(result); return NULL; }
    jmethodID read_method = method(env, stream, "read", "([B)I");
    for (;;) {
        jint received = (*env)->CallIntMethod(env, stream, read_method, block);
        if ((*env)->ExceptionCheck(env)) { free(result); result = NULL; break; }
        if (received < 0) break;
        if (!received || received > 8192) { free(result); result = NULL; break; }
        if ((size_t)received > *remaining) {
            *remaining = 0;
            free(result); result = NULL; break;
        }
        *remaining -= (size_t)received;
        if (used + (size_t)received + 1 > capacity) {
            capacity = (used + (size_t)received + 1) * 2;
            char *grown = realloc(result, capacity);
            if (!grown) { free(result); result = NULL; break; }
            result = grown;
        }
        (*env)->GetByteArrayRegion(env, block, 0, received, (jbyte *)(result + used));
        if ((*env)->ExceptionCheck(env)) { free(result); result = NULL; break; }
        used += (size_t)received;
    }
    (*env)->DeleteLocalRef(env, block);
    if (result && memchr(result, 0, used)) { free(result); result = NULL; }
    if (result) result[used] = 0;
    __android_log_print(ANDROID_LOG_INFO, "ChordReader",
        "STREAM_READ bytes=%zu native_capacity=%zu jni_block=8192 success=%d",
        used, capacity, result != NULL);
    return result;
}
static void deliver_request(FetchRequest *request) {
    Platform *platform = request->platform;
    pthread_mutex_lock(&platform->lifetime);
    int delivered = platform->alive &&
        write(platform->mailbox[1], &request, sizeof request) == sizeof request;
    pthread_mutex_unlock(&platform->lifetime);
    if (!delivered) discard_request(request);
}
static void *fetch_worker(void *data) {
    FetchRequest *request = data;
    JavaVM *vm = request->vm;
    JNIEnv *env = NULL;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK) {
        request->problem = strdup("Could not attach the network worker");
    } else {
        (*env)->PushLocalFrame(env, 24);
        jclass url_type = (*env)->FindClass(env, "java/net/URL");
        jobject url = (*env)->NewObject(env, url_type,
            (*env)->GetMethodID(env, url_type, "<init>", "(Ljava/lang/String;)V"), android_text(env, request->url));
        jobject connection = NULL;
        if (url && !(*env)->ExceptionCheck(env)) connection = (*env)->CallObjectMethod(env, url,
            method(env, url, "openConnection", "()Ljava/net/URLConnection;"));
        if (connection && !(*env)->ExceptionCheck(env)) {
            (*env)->CallVoidMethod(env, connection, method(env, connection, "setConnectTimeout", "(I)V"), 12000);
            (*env)->CallVoidMethod(env, connection, method(env, connection, "setReadTimeout", "(I)V"), 12000);
            (*env)->CallVoidMethod(env, connection, method(env, connection, "setRequestProperty",
                "(Ljava/lang/String;Ljava/lang/String;)V"), android_text(env, "User-Agent"),
                android_text(env, "ChordReader/Idric-development"));
            jobject stream = (*env)->CallObjectMethod(env, connection,
                method(env, connection, "getInputStream", "()Ljava/io/InputStream;"));
            if (stream && !(*env)->ExceptionCheck(env)) {
                size_t remaining = IMPORT_BYTES;
                request->text = read_stream(env, stream, &remaining);
                if (!(*env)->ExceptionCheck(env)) (*env)->CallVoidMethod(env, stream, method(env, stream, "close", "()V"));
            }
            report(env, "download chord source");
            (*env)->CallVoidMethod(env, connection, method(env, connection, "disconnect", "()V"));
        }
        report(env, "HTTP platform interface");
        if (!request->text) request->problem = strdup("Download failed, timed out, or exceeded 16 MiB");
        (*env)->PopLocalFrame(env, NULL);
        (*vm)->DetachCurrentThread(vm);
    }
    deliver_request(request);
    return NULL;
}
int platform_fetch(Platform *platform, const char *url, const char *ticket) {
    if (strncmp(url, "https://", 8) || platform->mailbox[0] < 0) return 0;
    FetchRequest *request = calloc(1, sizeof *request);
    if (!request) return 0;
    request->platform = platform; request->vm = platform->activity->vm;
    request->url = strdup(url); request->ticket = strdup(ticket);
    if (!request->url || !request->ticket) {
        free(request->url); free(request->ticket); free(request); return 0;
    }
    atomic_fetch_add(&platform->references, 1);
    pthread_t worker;
    if (pthread_create(&worker, NULL, fetch_worker, request)) { discard_request(request); return 0; }
    pthread_detach(worker);
    return 1;
}

static int worker_finished(int descriptor, int events, void *data) {
    (void)events;
    Platform *platform = data;
    uint64_t completed;
    if (read(descriptor, &completed, sizeof completed) == sizeof completed && platform->reader)
        reader_tick(platform->reader, 0); /* no extra elapsed time for scrolling */
    return 1;
}
static int timer_tick(int descriptor, int events, void *data) {
    (void)events;
    Platform *platform = data;
    uint64_t ticks;
    if (read(descriptor, &ticks, sizeof ticks) == sizeof ticks) {
        if (platform->scroll_pending) platform_scroll(platform, platform->requested_scroll);
        /* An expanded panel can hide the chart. Continue to poll pending
         * work, with no scroll time until the viewport becomes visible. */
        if (platform->reader)
            reader_tick(platform->reader, platform->scroll_pending ? 0 : (unsigned)(ticks * 20));
    }
    return 1;
}
static void resume_activity(ANativeActivity *activity) {
    Platform *platform = activity->instance;
    if (platform->reader) reader_event(platform->reader, "resume", "", "");
}
static void pause_activity(ANativeActivity *activity) {
    Platform *platform = activity->instance;
    char *title = entry_text(activity->env, platform->title_entry);
    char *body = entry_text(activity->env, platform->body_entry);
    if (platform->reader) reader_event(platform->reader, "suspend", title ? title : "", body ? body : "");
    free(title); free(body);
}
static void destroy_activity(ANativeActivity *activity) {
    Platform *platform = activity->instance;
    if (platform->reader) { reader_stop(platform->reader); platform->reader = NULL; }
    platform_finish_library(platform, 0);
    if (platform->completion >= 0) {
        ALooper_removeFd(platform->looper, platform->completion);
        close(platform->completion);
    }
    if (platform->timer >= 0) {
        if (platform->looper) ALooper_removeFd(platform->looper, platform->timer);
        close(platform->timer);
    }
    JNIEnv *env = activity->env;
    clear_reader_views(env, &platform->views);
    keep(env, &platform->title_entry, NULL); keep(env, &platform->body_entry, NULL);
    keep(env, &platform->scroll_view, NULL); keep(env, &platform->listener, NULL);
    if (platform->core.idric_class) (*env)->DeleteGlobalRef(env, platform->core.idric_class);
    Platform **link = &activities;
    while (*link && *link != platform) link = &(*link)->next;
    if (*link) *link = platform->next;
    pthread_mutex_lock(&platform->lifetime);
    platform->alive = 0;
    release_picker(env, platform);
    if (platform->mailbox[0] >= 0) {
        ALooper_removeFd(platform->looper, platform->mailbox[0]);
        FetchRequest *request;
        while (read(platform->mailbox[0], &request, sizeof request) == sizeof request) discard_request(request);
    }
    pthread_mutex_unlock(&platform->lifetime);
    release_platform(platform);
}
static char *document_name(JNIEnv *env, jobject resolver, jobject uri) {
    (*env)->PushLocalFrame(env, 16);
    jobjectArray columns = (*env)->NewObjectArray(env, 1, (*env)->FindClass(env, "java/lang/String"), NULL);
    (*env)->SetObjectArrayElement(env, columns, 0, android_text(env, "_display_name"));
    jobject cursor = (*env)->CallObjectMethod(env, resolver, method(env, resolver, "query",
        "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;"),
        uri, columns, NULL, NULL, NULL);
    char *name = NULL;
    if (!(*env)->ExceptionCheck(env) && cursor) {
        jboolean found = (*env)->CallBooleanMethod(env, cursor, method(env, cursor, "moveToFirst", "()Z"));
        if (!(*env)->ExceptionCheck(env) && found) {
            jstring value = (*env)->CallObjectMethod(env, cursor, method(env, cursor, "getString", "(I)Ljava/lang/String;"), 0);
            if (!(*env)->ExceptionCheck(env)) name = native_text(env, value);
        }
        report(env, "read document display name");
        (*env)->CallVoidMethod(env, cursor, method(env, cursor, "close", "()V"));
    }
    report(env, "query document metadata");
    if (!name) {
        jstring segment = (*env)->CallObjectMethod(env, uri, method(env, uri, "getLastPathSegment", "()Ljava/lang/String;"));
        if (!(*env)->ExceptionCheck(env)) name = native_text(env, segment);
        report(env, "read document path");
    }
    (*env)->PopLocalFrame(env, NULL);
    return name;
}

/* DocumentsUI commonly returns a ClipData with no data URI. Some providers
 * also mirror a selection in getData. Keep picker order and read each URI
 * once, even when two different files have the same display name. */
#define PICKER_LIMIT 256
static jobjectArray picker_uris(JNIEnv *env, jobject intent, const char **reason) {
    jobject clip = (*env)->CallObjectMethod(env, intent,
        method(env, intent, "getClipData", "()Landroid/content/ClipData;"));
    if ((*env)->ExceptionCheck(env)) return NULL;
    jint count = clip ? (*env)->CallIntMethod(env, clip, method(env, clip, "getItemCount", "()I")) : 0;
    if ((*env)->ExceptionCheck(env)) return NULL;
    *reason = "Select up to 256 files at a time";
    if (count > PICKER_LIMIT) return NULL;
    *reason = "The selection could not be read";
    jclass ordered = (*env)->FindClass(env, "java/util/LinkedHashSet");
    if (!ordered) return NULL;
    jobject uris = (*env)->NewObject(env, ordered, (*env)->GetMethodID(env, ordered, "<init>", "()V"));
    if (!uris) return NULL;
    jmethodID add = method(env, uris, "add", "(Ljava/lang/Object;)Z");
    jmethodID at = clip ? method(env, clip, "getItemAt", "(I)Landroid/content/ClipData$Item;") : NULL;
    for (jint i = 0; i < count; ++i) {
        jobject item = (*env)->CallObjectMethod(env, clip, at, i);
        if (!item || (*env)->ExceptionCheck(env)) return NULL;
        jobject uri = (*env)->CallObjectMethod(env, item, method(env, item, "getUri", "()Landroid/net/Uri;"));
        if ((*env)->ExceptionCheck(env)) return NULL;
        (*env)->CallBooleanMethod(env, uris, add, uri);
        (*env)->DeleteLocalRef(env, uri);
        (*env)->DeleteLocalRef(env, item);
        if ((*env)->ExceptionCheck(env)) return NULL;
    }
    jobject data = (*env)->CallObjectMethod(env, intent, method(env, intent, "getData", "()Landroid/net/Uri;"));
    if ((*env)->ExceptionCheck(env)) return NULL;
    if (data) (*env)->CallBooleanMethod(env, uris, add, data);
    if ((*env)->ExceptionCheck(env)) return NULL;
    jobjectArray result = (*env)->CallObjectMethod(env, uris, method(env, uris, "toArray", "()[Ljava/lang/Object;"));
    if (!result || (*env)->ExceptionCheck(env)) return NULL;
    jsize total = (*env)->GetArrayLength(env, result);
    if (total > PICKER_LIMIT) { *reason = "Select up to 256 files at a time"; return NULL; }
    return total ? result : NULL;
}

/* Content providers can wait on disk or the network. Only the worker touches
 * their streams. Activity destruction releases the globals under the same
 * lock used to take local references here. No View or Lua calls on this thread. */
static void *document_worker(void *data) {
    FetchRequest *request = data;
    Platform *platform = request->platform;
    JavaVM *vm = request->vm;
    JNIEnv *env = NULL;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) == JNI_OK) {
        pthread_mutex_lock(&platform->lifetime);
        jobject resolver = platform->alive ? (*env)->NewLocalRef(env, platform->picker_resolver) : NULL;
        jobjectArray uris = resolver ? (*env)->NewLocalRef(env, platform->picker_uris) : NULL;
        pthread_mutex_unlock(&platform->lifetime);
        report(env, "retain document picker result");
        size_t remaining = IMPORT_BYTES;
        for (size_t i = 0; uris && i < request->document_count && platform->alive; ++i) {
            if ((*env)->PushLocalFrame(env, 16) != JNI_OK) break;
            PickedDocument *item = &request->documents[i];
            jobject uri = (*env)->GetObjectArrayElement(env, uris, (jsize)i);
            if (uri && !(*env)->ExceptionCheck(env)) {
                item->title = document_name(env, resolver, uri);
                if (!remaining) item->error = "Selection exceeds 16 MiB";
                else {
                    jobject stream = (*env)->CallObjectMethod(env, resolver, method(env, resolver, "openInputStream",
                        "(Landroid/net/Uri;)Ljava/io/InputStream;"), uri);
                    if (stream && !(*env)->ExceptionCheck(env)) {
                        item->body = read_stream(env, stream, &remaining);
                        report(env, "read selected document");
                        (*env)->CallVoidMethod(env, stream, method(env, stream, "close", "()V"));
                        if (!item->body && !remaining) item->error = "Selection exceeds 16 MiB";
                    }
                }
            }
            report(env, "open or close selected document");
            (*env)->PopLocalFrame(env, NULL);
        }
        report(env, "read document selection");
        (*vm)->DetachCurrentThread(vm);
    }
    deliver_request(request);
    return NULL;
}
static void receive_selection(Platform *platform, jobject intent) {
    JNIEnv *env = platform->activity->env;
    const char *reason = "The selection could not be read";
    jobjectArray uris = intent ? picker_uris(env, intent, &reason) : NULL;
    if (!uris || (*env)->ExceptionCheck(env)) {
        report(env, "read picker URIs");
        reader_event(platform->reader, "import_failed", "", reason);
        return;
    }
    jsize count = (*env)->GetArrayLength(env, uris);
    if (platform->picker_uris || platform->mailbox[0] < 0) {
        reader_event(platform->reader, "import_failed", "", "File import is busy or unavailable");
        return;
    }
    jobject resolver = (*env)->CallObjectMethod(env, platform->activity->clazz,
        method(env, platform->activity->clazz, "getContentResolver", "()Landroid/content/ContentResolver;"));
    if (resolver && !(*env)->ExceptionCheck(env)) keep(env, &platform->picker_resolver, resolver);
    if (platform->picker_resolver) keep(env, &platform->picker_uris, uris);
    report(env, "prepare document picker worker");
    FetchRequest *request = platform->picker_uris ? calloc(1, sizeof *request) : NULL;
    if (request) {
        request->platform = platform; request->vm = platform->activity->vm;
        atomic_fetch_add(&platform->references, 1);
        request->documents = calloc((size_t)count, sizeof *request->documents);
        if (request->documents) {
            request->document_count = (size_t)count;
            pthread_t worker;
            if (!pthread_create(&worker, NULL, document_worker, request)) {
                pthread_detach(worker);
                char number[16];
                snprintf(number, sizeof number, "%d", count);
                reader_event(platform->reader, "import-start", number, "");
                return;
            }
        }
        discard_request(request);
    }
    release_picker(env, platform);
    reader_event(platform->reader, "import_failed", "", "File import could not start");
}
static void receive_intent(Platform *platform) {
    if (!platform->reader) return;
    JNIEnv *env = platform->activity->env;
    (*env)->PushLocalFrame(env, 24);
    int attempted = 0, received = 0;
    jobject intent = (*env)->CallObjectMethod(env, platform->activity->clazz,
        method(env, platform->activity->clazz, "getIntent", "()Landroid/content/Intent;"));
    jobject uri = (*env)->CallObjectMethod(env, intent, method(env, intent, "getData", "()Landroid/net/Uri;"));
    if (!uri) {
        jobject shared = (*env)->CallObjectMethod(env, intent, method(env, intent, "getParcelableExtra",
            "(Ljava/lang/String;)Landroid/os/Parcelable;"), android_text(env, "android.intent.extra.STREAM"));
        if (shared || (*env)->ExceptionCheck(env)) attempted = 1;
        if (shared && !(*env)->ExceptionCheck(env)) {
            jclass uri_type = (*env)->FindClass(env, "android/net/Uri");
            if (uri_type && (*env)->IsInstanceOf(env, shared, uri_type)) uri = shared;
        }
        report(env, "read shared document URI");
    }
    /* A file share can also carry a caption. Read the file, not its caption. */
    jstring text = uri ? NULL : (*env)->CallObjectMethod(env, intent, method(env, intent, "getStringExtra",
        "(Ljava/lang/String;)Ljava/lang/String;"), android_text(env, "android.intent.extra.TEXT"));
    if (text) {
        attempted = 1;
        char *source = native_text(env, text);
        jstring supplied_title = (*env)->CallObjectMethod(env, intent, method(env, intent, "getStringExtra",
            "(Ljava/lang/String;)Ljava/lang/String;"), android_text(env, "android.intent.extra.TITLE"));
        if (!supplied_title) supplied_title = (*env)->CallObjectMethod(env, intent, method(env, intent, "getStringExtra",
            "(Ljava/lang/String;)Ljava/lang/String;"), android_text(env, "android.intent.extra.SUBJECT"));
        char *title = native_text(env, supplied_title);
        if (source) { received = 1; reader_event(platform->reader, "incoming", title && *title ? title : "Imported song", source); }
        free(source); free(title);
    } else {
        if (uri) {
            attempted = 1;
            jobject resolver = (*env)->CallObjectMethod(env, platform->activity->clazz,
                method(env, platform->activity->clazz, "getContentResolver", "()Landroid/content/ContentResolver;"));
            jobject stream = (*env)->CallObjectMethod(env, resolver, method(env, resolver, "openInputStream",
                "(Landroid/net/Uri;)Ljava/io/InputStream;"), uri);
            if (stream && !(*env)->ExceptionCheck(env)) {
                size_t remaining = IMPORT_BYTES;
                char *source = read_stream(env, stream, &remaining);
                report(env, "read imported document");
                (*env)->CallVoidMethod(env, stream, method(env, stream, "close", "()V"));
                report(env, "close imported document");
                char *name = document_name(env, resolver, uri);
                if (source) { received = 1; reader_event(platform->reader, "incoming", name ? name : "Imported song", source); }
                free(source); free(name);
            }
        }
    }
    report(env, "import shared song or document URI");
    if (attempted && !received) reader_event(platform->reader, "import_failed", "", "");
    (*env)->PopLocalFrame(env, NULL);
}
static Platform *platform_for_activity(JNIEnv *env, jobject activity) {
    for (Platform *platform = activities; platform; platform = platform->next)
        if ((*env)->IsSameObject(env, activity, platform->activity->clazz)) return platform;
    return NULL;
}
static void activity_new_intent(JNIEnv *env, jobject activity, jobject intent) {
    Platform *platform = platform_for_activity(env, activity);
    if (!platform) return;
    jclass parent = (*env)->FindClass(env, "android/app/NativeActivity");
    (*env)->CallNonvirtualVoidMethod(env, activity, parent,
        (*env)->GetMethodID(env, parent, "onNewIntent", "(Landroid/content/Intent;)V"), intent);
    (*env)->DeleteLocalRef(env, parent);
    (*env)->CallVoidMethod(env, activity, method(env, activity, "setIntent", "(Landroid/content/Intent;)V"), intent);
    if (!(*env)->ExceptionCheck(env)) receive_intent(platform);
    report(env, "receive Android intent callback");
}
static void receive_chart(JNIEnv *env, Platform *platform, jint result, jobject intent) {
    if (!platform->reader) return;
    send_live_draft(platform);
    char *json = NULL;
    if (result == -1 && intent) {
        jstring value = (*env)->CallObjectMethod(env, intent, method(env, intent, "getStringExtra",
            "(Ljava/lang/String;)Ljava/lang/String;"), android_text(env, "org.isomorphisms.ib.chart_snapshot"));
        if (value && !(*env)->ExceptionCheck(env)) {
            /* Bound the Android string before allocating its UTF-8 copy. */
            jsize units = (*env)->GetStringLength(env, value);
            if (units > 0 && units <= 131072) json = native_text(env, value);
        }
        report(env, "read returned IB chart");
    }
    const char *event = json ? "chart-result" : result == 0 ? "chart-cancelled" : "chart-failed";
    reader_event(platform->reader, event, "", json ? json : "");
    free(json);
}
static void activity_result(JNIEnv *env, jobject activity, jint request, jint result, jobject intent) {
    Platform *platform = platform_for_activity(env, activity);
    if (!platform || (request != 4101 && request != 4102 && request != 4105)) return;
    (*env)->PushLocalFrame(env, 24);
    jclass parent = (*env)->FindClass(env, "android/app/NativeActivity");
    (*env)->CallNonvirtualVoidMethod(env, activity, parent,
        (*env)->GetMethodID(env, parent, "onActivityResult", "(IILandroid/content/Intent;)V"), request, result, intent);
    if (request == 4102 && !platform->pending_export) {
        platform->pending_export = platform_read(platform, "pending-export.txt");
        if (platform->pending_export) platform->pending_export_size = strlen(platform->pending_export);
    }
    if (request == 4105) {
        receive_chart(env, platform, result, intent);
    } else if (result == -1 && request == 4101 && platform->reader) {
        /* The result belongs to this request, not to the launch intent. */
        receive_selection(platform, intent);
    } else if (result == -1 && request == 4102 && intent) {
        jobject uri = (*env)->CallObjectMethod(env, intent, method(env, intent, "getData", "()Landroid/net/Uri;"));
        if (uri && platform->pending_export) {
            jobject resolver = (*env)->CallObjectMethod(env, activity,
                method(env, activity, "getContentResolver", "()Landroid/content/ContentResolver;"));
            jobject stream = (*env)->CallObjectMethod(env, resolver, method(env, resolver, "openOutputStream",
                "(Landroid/net/Uri;)Ljava/io/OutputStream;"), uri);
            if (stream && !(*env)->ExceptionCheck(env)) {
                jbyteArray bytes = (*env)->NewByteArray(env, (jsize)platform->pending_export_size);
                if (bytes) {
                    (*env)->SetByteArrayRegion(env, bytes, 0, (jsize)platform->pending_export_size,
                        (const jbyte *)platform->pending_export);
                    (*env)->CallVoidMethod(env, stream, method(env, stream, "write", "([B)V"), bytes);
                }
                int passed = bytes && !(*env)->ExceptionCheck(env);
                report(env, "write exported document");
                (*env)->CallVoidMethod(env, stream, method(env, stream, "close", "()V"));
                passed = passed && !(*env)->ExceptionCheck(env);
                report(env, "close exported document");
                reader_event(platform->reader, passed ? "exported" : "export_failed", "", "");
            } else {
                report(env, "open export document");
                reader_event(platform->reader, "export_failed", "", "");
            }
        }
    }
    if (request == 4102) {
        free(platform->pending_export); platform->pending_export = NULL;
        char *spool = private_path(platform, "pending-export.txt");
        if (spool) { unlink(spool); free(spool); }
    }
    report(env, "Android document callback");
    (*env)->PopLocalFrame(env, NULL);
}
void ANativeActivity_onCreate(ANativeActivity *activity, void *saved, size_t saved_size) {
    (void)saved; (void)saved_size;
    __android_log_print(ANDROID_LOG_INFO, "ChordReader", "ACTIVITY_CREATE");
    Platform *platform = calloc(1, sizeof *platform);
    if (!platform) return;
    platform->activity = activity; platform->timer = -1;
    platform->completion = -1;
    platform->mailbox[0] = -1; platform->mailbox[1] = -1;
    atomic_init(&platform->references, 1);
    atomic_init(&platform->alive, 1);
    platform->next = activities; activities = platform;
    activity->instance = platform;
    activity->callbacks->onPause = pause_activity;
    activity->callbacks->onResume = resume_activity;
    activity->callbacks->onDestroy = destroy_activity;
    pthread_mutex_init(&platform->lifetime, NULL);
    JNIEnv *env = activity->env;
    (*env)->PushLocalFrame(env, 16);
    /* NativeActivity takes the surface and input queue before this callback.
     * This application uses ordinary platform Views, so return both to the
     * framework before the window is attached. Otherwise Views neither draw
     * nor receive touch events despite successful application startup. */
    jobject window = (*env)->CallObjectMethod(env, activity->clazz,
        method(env, activity->clazz, "getWindow", "()Landroid/view/Window;"));
    (*env)->CallVoidMethod(env, window, method(env, window, "takeSurface",
        "(Landroid/view/SurfaceHolder$Callback2;)V"), NULL);
    (*env)->CallVoidMethod(env, window, method(env, window, "takeInputQueue",
        "(Landroid/view/InputQueue$Callback;)V"), NULL);
    report(env, "return surface and input to platform Views");
    jclass activity_type = (*env)->GetObjectClass(env, activity->clazz);
    JNINativeMethod document_callbacks[] = {
        { "onActivityResult", "(IILandroid/content/Intent;)V", (void *)activity_result },
        { "onNewIntent", "(Landroid/content/Intent;)V", (void *)activity_new_intent }
    };
    if ((*env)->RegisterNatives(env, activity_type, document_callbacks, 2) != JNI_OK) {
        report(env, "register document and intent callbacks"); (*env)->PopLocalFrame(env, NULL); return;
    }
    jobject loader = (*env)->CallObjectMethod(env, activity->clazz,
        method(env, activity->clazz, "getClassLoader", "()Ljava/lang/ClassLoader;"));
    jclass type = (*env)->CallObjectMethod(env, loader,
        method(env, loader, "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;"),
        android_text(env, "org.isomorphisms.NativeClickListener"));
    if (!type || (*env)->ExceptionCheck(env)) { report(env, "load direct DEX listener"); (*env)->PopLocalFrame(env, NULL); return; }
    JNINativeMethod callback = { "onClick", "(Landroid/view/View;)V", (void *)clicked };
    if ((*env)->RegisterNatives(env, type, &callback, 1) != JNI_OK) {
        report(env, "register native View callback"); (*env)->PopLocalFrame(env, NULL); return;
    }
    jobject listener = (*env)->NewObject(env, type, (*env)->GetMethodID(env, type, "<init>", "()V"));
    keep(env, &platform->listener, listener);
    (*env)->PopLocalFrame(env, NULL);
    platform->looper = ALooper_forThread();
    if (platform->looper && !pipe2(platform->mailbox, O_NONBLOCK | O_CLOEXEC) &&
        ALooper_addFd(platform->looper, platform->mailbox[0], ALOOPER_POLL_CALLBACK,
            ALOOPER_EVENT_INPUT, fetch_finished, platform) < 0) {
        close(platform->mailbox[0]); close(platform->mailbox[1]);
        platform->mailbox[0] = platform->mailbox[1] = -1;
    }
    if (platform->looper) platform->timer = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
    if (platform->timer >= 0) {
        struct itimerspec interval = { .it_interval = {0, 20000000}, .it_value = {0, 20000000} };
        if (timerfd_settime(platform->timer, 0, &interval, NULL) ||
            ALooper_addFd(platform->looper, platform->timer, ALOOPER_POLL_CALLBACK,
                ALOOPER_EVENT_INPUT, timer_tick, platform) < 0) {
            close(platform->timer);
            platform->timer = -1;
        }
    }
    if (platform->timer >= 0) {
        platform->completion = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
        if (platform->completion >= 0 &&
            ALooper_addFd(platform->looper, platform->completion, ALOOPER_POLL_CALLBACK,
                ALOOPER_EVENT_INPUT, worker_finished, platform) < 0) {
            close(platform->completion);
            platform->completion = -1;
        }
    }
    platform->reader = reader_start(platform);
    receive_intent(platform);
    __android_log_print(ANDROID_LOG_INFO, "ChordReader", "PLATFORM_CREATED package=org.isomorphisms.chordreader.dev");
}
