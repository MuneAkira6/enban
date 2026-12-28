#include "CVLC.h"
#include <stdio.h>
#include <stdlib.h>

struct sink { enban_message_cb callback; void *context; };

static void on_log(void *data, int level, const libvlc_log_t *entry, const char *format, va_list args) {
    struct sink *sink = data;
    const char *module = NULL, *file = NULL;
    unsigned line = 0;
    char text[2048];
    libvlc_log_get_context(entry, &module, &file, &line);
    vsnprintf(text, sizeof text, format, args);
    sink->callback(sink->context, level, module ? module : "", text);
}

static void on_error(void *data, const char *title, const char *text) {
    struct sink *sink = data;
    (void)title;
    sink->callback(sink->context, LIBVLC_ERROR, "dialog", text);
}

void enban_attach_messages(libvlc_instance_t *vlc, enban_message_cb callback, void *context) {
    struct sink *sink = malloc(sizeof *sink);   // 和 vlc 同寿命，整个进程只有一个
    if (!sink) return;
    *sink = (struct sink){ callback, context };
    libvlc_log_set(vlc, on_log, sink);
    libvlc_dialog_set_callbacks(vlc, &(libvlc_dialog_cbs){ .pf_display_error = on_error }, sink);
}
