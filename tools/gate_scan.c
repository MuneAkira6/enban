/* 闸门在真碟上开多久：直接用 plugin/deint_gate.c 的判法，不过 VLC。从标准输入读 1920×1080 的亮度，一张接一张。
 * 编译：clang -O2 -w -D__PLUGIN__ -Ivendor/vlc/plugin-include tools/gate_scan.c -o <输出> -Lvendor/vlc/lib -lvlccore -Wl,-rpath,$PWD/vendor/vlc/lib
 * 用法见 gate_scan.sh。输出：总张数、闸门开着的张数、每次开的位置（第几张：那一张的千分比） */
#include "../plugin/deint_gate.c"
#include <stdio.h>

int main(void)
{
    enum { W = 1920, H = 1080 };
    static uint8_t data[3][W * H];
    picture_t pics[3];
    filter_sys_t sys = { 0 };
    long n = 0, open = 0, until = -1;
    memset(pics, 0, sizeof pics);
    for (int i = 0; i < 3; i++)
        pics[i].p[0] = (plane_t){ .p_pixels = data[i], .i_lines = H, .i_pitch = W, .i_pixel_pitch = 1, .i_visible_lines = H, .i_visible_pitch = W }, pics[i].b_top_field_first = true;
    char where[4096] = "";
    for (; fread(data[n % 3], W * H, 1, stdin) == 1; n++)
    {
        if (SeesCombing(&sys, &pics[n % 3]))
        {
            if (n > until && strlen(where) < 4000) sprintf(where + strlen(where), " %ld:%d", n, sys.votes[(sys.count - 1) % WINDOW]);
            until = n + 300;
        }
        open += n <= until;
        sys.last = &pics[n % 3];
    }
    printf("%ld %ld%s\n", n, open, where);
}
