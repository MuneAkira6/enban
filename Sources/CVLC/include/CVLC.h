// libVLC 的头文件，加上 Swift 里写不了的一层：日志回调带 va_list，在这里拼成字符串。
#ifndef ENBAN_CVLC_H
#define ENBAN_CVLC_H

#include <vlc/vlc.h>

/// level 同 libvlc_log_level：0 调试、2 信息、3 警告、4 错误。在 VLC 的线程上调用。
typedef void (*enban_message_cb)(void *context, int level, const char *module, const char *message);

/// 日志和出错对话框都送到 callback；对话框的 module 是 "dialog"，level 是 4。
void enban_attach_messages(libvlc_instance_t *vlc, enban_message_cb callback, void *context);

#endif
