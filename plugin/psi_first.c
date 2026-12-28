/* 自己写的 VLC 插件：把节目表（PAT、PMT）挪到最前面，再交给 VLC 的 TS 解析器；顺便告诉 VLC 从第一张画面开始放。
 *
 * VLC 每次跳转、换章都重建 TS 解析器（bluray.c 的 blurayRestartParser，那里的注释说这是权宜之计，应该清空重用）。
 * 新的解析器读到 PAT 之前不认识任何流，前面的包全丢掉。而蓝光落点的第一个包就是关键帧的开头，
 * 于是整组画面连同它的参数集一起没了：出画面慢，落点偏后半秒，参数集每组都变的碟还会整屏灰一下。
 * mpv 跳转时留着解析器不重建；FFmpeg 的 mpegts_read_header 先往前读到节目表，再倒回去从头解析。
 * 这里倒不回去，所以把节目表挪到前面，效果一样。量的数在 docs/事实.md「跳转后花屏」。
 *
 * 流的时钟比第一张画面的显示时间早约 0.9 秒。不说一声，VLC 就从那里起表：跳转后画面冻住、声音先断后续。
 * 告诉它从第一张画面起放，它会把前面的先读掉，VLC 精确跳转走的就是这条路。
 *
 * VLC 按分数挑解析器，这个模块分数高，先被试到。它只把输入流换成过滤过的，然后报「不认识」，VLC 就接着用自己的。
 * 由 scripts/setup-vlc.sh 编译；改了要重跑它，光跑 build-app.sh 不行（插件清单 plugins.dat 也要跟着重新生成）。
 */
#define MODULE_STRING "enban_psi_first"
#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_demux.h>
#include <vlc_stream.h>
#include <vlc_block.h>
#include <vlc_es_out.h>

#define PACKET 192                  /* 蓝光的包：4 字节到达时刻＋188 字节 */
#define LIMIT (4 * 1024 * 1024)     /* 规范要求 0.1 秒内必有节目表，读这么多还没有就不管了 */

struct stream_sys_t
{
    block_t *held;                  /* 还没送出去的 */
    int64_t pts;                    /* 第一张画面的显示时间，90 kHz；没找到是 -1 */
};

static uint16_t Pid(const uint8_t *p) { return (p[5] & 0x1f) << 8 | p[6]; }

/* 单个包里的表内容；开头的包跳过 pointer_field。 */
static const uint8_t *Payload(const uint8_t *p, size_t *size)
{
    size_t at = 8;
    if (!(p[7] & 0x10)) return NULL;
    if (p[7] & 0x20) at += 1 + p[8];
    if ((p[5] & 0x40) && at < PACKET) at += 1 + p[at];
    if (at >= PACKET) return NULL;
    *size = PACKET - at;
    return p + at;
}

/* 在 data 里找一张完整的表，把它占的包的位置记进 where，返回包数；没找全返回 0。 */
static int FindTable(const uint8_t *data, size_t size, uint16_t pid, size_t from, size_t where[], int max)
{
    int count = 0;
    size_t need = 0, have = 0;
    for (size_t at = from; at + PACKET <= size; at += PACKET)
    {
        const uint8_t *p = data + at;
        size_t n;
        if (p[4] != 0x47 || Pid(p) != pid) continue;
        const uint8_t *body = Payload(p, &n);
        if (!body) continue;
        if (p[5] & 0x40)
        {
            if (n < 3) continue;
            count = 0; have = 0;
            need = 3 + ((body[1] & 0x0f) << 8 | body[2]);
        }
        else if (!need) continue;
        if (count == max) return 0;
        where[count++] = at;
        have += n;
        if (have >= need) return count;
    }
    return 0;
}

static void Blank(uint8_t *p) { p[5] = 0x1f; p[6] = 0xff; p[7] = 0x10; }

/* VLC 跳转后会先塞几个「这里不连续」的假包（bluray.c 的 notifyDiscontinuityToParser），排在节目表前面，本来会被丢掉。
 * 表挪到前面后它们就生效了：上下两场装在一起的碟，VLC 的打包器交出上场后又重置一次，扔掉下场和后面整组，
 * 落单的上场让 FFmpeg 从此每张都配错。所以照旧丢掉。 */
static bool IsFake(const uint8_t *p) { return (p[7] & 0x20) && p[9] == 0x82 && !memcmp(p + 11, "VLC_DISCONTINU", 14); }

/* 节目表齐了就把它挪到最前面（原来的位置改成空包），返回 true。 */
static bool Reorder(block_t **held)
{
    block_t *b = *held;
    size_t where[1 + 8], n;
    if (FindTable(b->p_buffer, b->i_buffer, 0, 0, where, 1) != 1) return false;
    const uint8_t *pat = Payload(b->p_buffer + where[0], &n);
    if (n < 12) return false;
    uint16_t pmt = 0;
    for (size_t i = 8; i + 4 <= n && i + 4 <= 3u + ((pat[1] & 0x0f) << 8 | pat[2]) - 4 && !pmt; i += 4)
        if (pat[i] << 8 | pat[i + 1]) pmt = (pat[i + 2] & 0x1f) << 8 | pat[i + 3];
    int count = pmt ? FindTable(b->p_buffer, b->i_buffer, pmt, 0, where + 1, 8) : 0;
    if (!count) return false;
    block_t *front = block_Alloc((1 + count) * PACKET);
    if (!front) return true;
    for (size_t at = 0; at + PACKET <= b->i_buffer; at += PACKET) if (IsFake(b->p_buffer + at)) Blank(b->p_buffer + at);
    for (int i = 0; i <= count; i++)
    {
        uint8_t *p = b->p_buffer + where[i];
        memcpy(front->p_buffer + i * PACKET, p, PACKET);
        Blank(p);
    }
    front->p_next = b;
    *held = front;
    return true;
}

/* 主视频的 PID 在蓝光里固定是 0x1011。 */
static int64_t FirstPts(const block_t *b)
{
    for (; b; b = b->p_next)
        for (size_t at = 0; at + PACKET <= b->i_buffer; at += PACKET)
        {
            const uint8_t *p = b->p_buffer + at;
            if (p[4] != 0x47 || Pid(p) != 0x1011 || !(p[5] & 0x40) || !(p[7] & 0x10)) continue;
            const uint8_t *q = p + 8 + ((p[7] & 0x20) ? 1 + p[8] : 0);
            if (q + 14 > p + PACKET || q[0] || q[1] || q[2] != 1 || !(q[7] & 0x80)) continue;
            return (int64_t)(q[9] >> 1 & 7) << 30 | q[10] << 22 | (q[11] >> 1) << 15 | q[12] << 7 | q[13] >> 1;
        }
    return -1;
}

static block_t *Block(stream_t *s, bool *eof)
{
    struct stream_sys_t *sys = s->p_sys;
    block_t *b = sys->held;
    if (b)
    {
        sys->held = b->p_next;
        b->p_next = NULL;
        return b;
    }
    b = vlc_stream_ReadBlock(s->p_source);
    if (!b) *eof = vlc_stream_Eof(s->p_source);
    return b;
}

static int Control(stream_t *s, int query, va_list args) { return vlc_stream_vaControl(s->p_source, query, args); }

static int OpenFilter(vlc_object_t *object)
{
    stream_t *s = (stream_t *)object;
    struct stream_sys_t *sys = malloc(sizeof *sys);
    if (!sys) return VLC_ENOMEM;
    block_t *all = NULL;
    while (!all || all->i_buffer < LIMIT)
    {
        block_t *b = vlc_stream_ReadBlock(s->p_source);
        if (!b) break;
        size_t size = all ? all->i_buffer : 0;
        if (!all) all = b;
        else
        {
            block_t *more = block_Realloc(all, 0, size + b->i_buffer);
            if (!more) { block_Release(b); all = NULL; break; }
            all = more;
            memcpy(all->p_buffer + size, b->p_buffer, b->i_buffer);
            block_Release(b);
        }
        if (Reorder(&all)) break;
    }
    *sys = (struct stream_sys_t){ .held = all, .pts = FirstPts(all) };
    s->p_sys = sys;
    s->pf_block = Block;
    s->pf_control = Control;
    return VLC_SUCCESS;
}

static void CloseFilter(vlc_object_t *object)
{
    struct stream_sys_t *sys = ((stream_t *)object)->p_sys;
    block_ChainRelease(sys->held);
    free(sys);
}

static int OpenDemux(vlc_object_t *object)
{
    demux_t *demux = (demux_t *)object;
    const uint8_t *peek;
    if (vlc_stream_Peek(demux->s, &peek, PACKET) == PACKET && peek[4] == 0x47)
    {
        stream_t *filtered = vlc_stream_FilterNew(demux->s, MODULE_STRING);
        if (filtered)
        {
            demux->s = filtered;                /* 解析器关掉时会连同原来的流一起释放 */
            const int64_t pts = ((struct stream_sys_t *)filtered->p_sys)->pts;
            /* 没找到也要设成 0：上一段留下的值可能比这一段的时间大，会把这一段全当成还没到、不放出来 */
            es_out_Control(demux->out, ES_OUT_SET_NEXT_DISPLAY_TIME, (int64_t)(pts < 0 ? 0 : VLC_TICK_0 + pts * 100 / 9));
        }
    }
    return VLC_EGENERIC;
}

vlc_module_begin()
    set_shortname("PSI first")
    set_description("Move PAT and PMT to the front of Blu-ray transport streams")
    set_category(CAT_INPUT)
    set_subcategory(SUBCAT_INPUT_DEMUX)
    set_capability("demux", 20)
    set_callbacks(OpenDemux, NULL)
    add_shortcut("ts")
    add_submodule()
        set_capability("stream_filter", 0)
        set_callbacks(OpenFilter, CloseFilter)
        add_shortcut(MODULE_STRING)
vlc_module_end()
