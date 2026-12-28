/* 自己写的 VLC 插件：看到梳齿才去隔行。
 *
 * 1080i 的碟绝大部分画面其实是逐行的，VLC 照着码流的标志全程去隔行，整机的电 86% 花在这上面（docs/事实.md「性能」）。
 * 真隔行散在片头、特典、菜单和正片的动画里，也有标着逐行、其实隔行的，所以不能关掉，也不能信标志，只能看画面。
 *
 * VLC 按名字「deinterlace」找滤镜，这个插件也叫这个名字、分数更高，先被选中。它自己再去开 VLC 原来那个。
 * 闸门关着时画面原样交出去；看到梳齿就开，交给原来的滤镜；HOLD 时间里没再看到才关。Player.swift 里 --deinterlace=1 让它一直装着。
 * 由 scripts/setup-vlc.sh 编译，注意同 psi_first.c。改了判法跑 tools/gate_check.py 和 tools/comb_scan.py。
 */
#define MODULE_STRING "enban_deint_gate"
#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_filter.h>
#include <vlc_picture.h>
#include <vlc_modules.h>

#define BLOCK  16                       /* 一块 16×16 */
#define WEAK   3                        /* 有梳齿的块占千分之几算一票；WINDOW 张里有两票、没有反对票就开 */
#define STRONG 40                       /* 一张就到这个数，马上开 */
#define WINDOW 12
#define HOLD   (10 * CLOCK_FREQ)
#define INNER  "enban-deint-inner"      /* 有这个变量，说明是我自己在找原来的滤镜 */

struct filter_sys_t
{
    filter_t *real;
    picture_t *last;                    /* 前一张。只能留一张：多留一张，系统就把整组解码线程挪到快核上，整机多花 0.6 瓦（量的） */
    int votes[WINDOW];
    unsigned count;
    bool open;
    mtime_t until;
};

/* 有梳齿的块占千分之几，正负是哪一场在前。
 * 一块先只看这一张：隔一行的差明显大于隔两行的，才像有梳齿。再和前一张比：真隔行时「这张的上场＋前一张的下场」和
 * 「前一张的上场＋这张的下场」一轻一重，逐行的两边一样重。拍到的 LED 屏、细条纹也会冒出来，但是正负乱跳；真隔行的一直同号。 */
static int Combed(const plane_t *now, const plane_t *before)
{
    const int pitch = now->i_pitch, old = before->i_pitch, across = __MIN(now->i_visible_pitch / BLOCK, 256);
    int balance = 0, blocks = 0;
    for (int y = 6; y + BLOCK + 2 <= now->i_visible_lines; y += BLOCK)
    {
        uint32_t near[256] = { 0 }, far[256] = { 0 };
        for (int r = y; r < y + BLOCK; r++)
        {
            const uint8_t *c = now->p_pixels + r * pitch;
            for (int k = 0; k < across; k++)
            {
                uint16_t one = 0, two = 0;
                for (int x = BLOCK * k; x < BLOCK * (k + 1); x++)
                {
                    one += abs(c[x - pitch] + c[x + pitch] - 2 * c[x]);
                    two += abs(c[x - 2 * pitch] + c[x + 2 * pitch] - 2 * c[x]);
                }
                near[k] += one;
                far[k] += two;
            }
        }
        for (int k = 0; k < across; k++, blocks++)
        {
            if (near[k] <= 16 * BLOCK * BLOCK || near[k] <= 2 * far[k]) continue;
            uint32_t top = 0, bottom = 0;
            for (int r = y + 1; r < y + BLOCK; r += 2)
            {
                const uint8_t *c = now->p_pixels + r * pitch + BLOCK * k, *o = before->p_pixels + r * old + BLOCK * k;
                for (int x = 0; x < BLOCK; x++)
                {
                    top += abs(c[x - pitch] + c[x + pitch] - 2 * o[x]);
                    bottom += abs(o[x - old] + o[x + old] - 2 * c[x]);
                }
            }
            balance += (10 * bottom > 13 * top) - (10 * top > 13 * bottom);
        }
    }
    return blocks ? balance * 1000 / blocks : 0;
}

static bool SeesCombing(filter_sys_t *sys, const picture_t *pic)
{
    int share = sys->last ? Combed(&pic->p[0], &sys->last->p[0]) : 0;
    if (!pic->b_top_field_first) share = -share;
    sys->votes[sys->count++ % WINDOW] = share;
    int yes = 0, no = 0;
    for (int i = 0; i < WINDOW; i++) { yes += sys->votes[i] >= WEAK; no += sys->votes[i] <= 1 - WEAK; }
    return share >= STRONG || (yes >= 2 && !no);
}

static void Forget(filter_sys_t *sys)
{
    if (sys->last) picture_Release(sys->last);
    sys->last = NULL;
    memset(sys->votes, 0, sizeof sys->votes);
    if (sys->real->pf_flush) sys->real->pf_flush(sys->real);
    sys->open = false;
}

static picture_t *Deinterlace(filter_sys_t *sys, picture_t *pic) { return sys->real->pf_video_filter(sys->real, pic); }

static void Drop(picture_t *pic)
{
    while (pic) { picture_t *next = pic->p_next; picture_Release(pic); pic = next; }
}

/* yadif 要前后各一张，所以晚一张出：这次交进去，出来的是上一张。开的时候先拿前一张预热（已经显示过，出来的不要），
 * 它收到第二张时会原样交回来，也不要，这一张等下次出；关的时候把它还欠着的那张要回来，再接上这一张。这样开和关都不丢画面、不重复。 */
static picture_t *Filter(filter_t *filter, picture_t *pic)
{
    filter_sys_t *sys = filter->p_sys;
    const mtime_t date = pic->date;
    const bool combing = SeesCombing(sys, pic), opening = combing && !sys->open;
    if (sys->last)
    {
        if (opening) Drop(Deinterlace(sys, sys->last));
        else picture_Release(sys->last);
    }
    sys->last = picture_Hold(pic);
    if (combing) sys->until = date + HOLD;

    if (opening)
    {
        msg_Dbg(filter, "combing at picture %u, deinterlacing", sys->count);
        sys->open = true;
        Drop(Deinterlace(sys, pic));
        return NULL;
    }
    if (!sys->open) return pic;
    if (date <= sys->until) return Deinterlace(sys, pic);

    msg_Dbg(filter, "no combing for a while, stopped at picture %u", sys->count);
    picture_t *out = Deinterlace(sys, picture_Hold(pic)), **end = &out;
    while (*end) end = &(*end)->p_next;
    *end = pic;
    if (sys->real->pf_flush) sys->real->pf_flush(sys->real);
    sys->open = false;
    return out;
}

/* 24 帧的一定是逐行，不用看。 */
static picture_t *Pass(filter_t *filter, picture_t *pic) { VLC_UNUSED(filter); return pic; }

static void Flush(filter_t *filter) { Forget(filter->p_sys); }

static picture_t *NewPicture(filter_t *real) { return filter_NewPicture((filter_t *)real->owner.sys); }

static int Open(vlc_object_t *object)
{
    filter_t *filter = (filter_t *)object;
    const video_format_t *in = &filter->fmt_in.video;
    if (var_Type(object->obj.parent, INNER) || in->i_chroma != VLC_CODEC_I420) return VLC_EGENERIC;     /* 别的格式让给原来的 */
    if (in->i_frame_rate_base && in->i_frame_rate < 24.5 * in->i_frame_rate_base)
    {
        filter->pf_video_filter = Pass;
        return VLC_SUCCESS;
    }
    filter_sys_t *sys = calloc(1, sizeof *sys);
    filter_t *real = sys ? vlc_object_create(filter, sizeof *real) : NULL;
    if (!real) { free(sys); return VLC_ENOMEM; }
    var_Create(filter, INNER, VLC_VAR_VOID);
    es_format_Copy(&real->fmt_in, &filter->fmt_in);
    es_format_Copy(&real->fmt_out, &filter->fmt_out);
    real->owner = (filter_owner_t){ .sys = filter, .video = { .buffer_new = NewPicture } };
    real->p_module = module_need(real, "video filter", "deinterlace", true);
    if (!real->p_module)
    {
        es_format_Clean(&real->fmt_in);
        es_format_Clean(&real->fmt_out);
        vlc_object_release(real);
        free(sys);
        return VLC_EGENERIC;
    }
    sys->real = real;
    filter->p_sys = sys;
    filter->pf_video_filter = Filter;
    filter->pf_flush = Flush;
    return VLC_SUCCESS;
}

static void Close(vlc_object_t *object)
{
    filter_sys_t *sys = ((filter_t *)object)->p_sys;
    if (!sys) return;
    Forget(sys);
    module_unneed(sys->real, sys->real->p_module);
    es_format_Clean(&sys->real->fmt_in);
    es_format_Clean(&sys->real->fmt_out);
    vlc_object_release(sys->real);
    free(sys);
}

vlc_module_begin()
    set_shortname("Deinterlace gate")
    set_description("Deinterlace only while combing is visible")
    set_category(CAT_VIDEO)
    set_subcategory(SUBCAT_VIDEO_VFILTER)
    set_capability("video filter", 10)
    set_callbacks(Open, Close)
    add_shortcut("deinterlace")
vlc_module_end()
