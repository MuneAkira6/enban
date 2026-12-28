// 测试用的假 provider：接口和 libbluray 要的一样，只会还原 make_disc.py --encrypted 的异或，没有 AACS 算法，也没有密钥。
// RESULT：打开时返回的错误码，0 是成功。FAIL_AFTER：还原多少个 6144 字节的单元后失灵，不写就一直好用。
// BD+ 部分全是空桩，只验证宿主接线，不含任何 BD+ 算法。BDPLUS_FAIL：bdplus_init 返回空指针，模拟 BD+ 库不工作。
#include <stdint.h>
#include <stdlib.h>
#ifndef RESULT
#define RESULT 0
#endif
#ifndef FAIL_AFTER
#define FAIL_AFTER INT64_MAX
#endif

static int64_t units;

void *aacs_init(void) { return &units; }
int aacs_open_device(void *aacs, const char *device, const char *keyfile) { units = 0; return RESULT; }
void aacs_close(void *aacs) {}

int aacs_decrypt_unit(void *aacs, uint8_t *unit) {
    if (units++ >= FAIL_AFTER) return 0;
    if (!(unit[0] & 0xC0)) return 1;
    unit[0] &= 0x3F;
    for (int i = 16; i < 6144; i++) unit[i] ^= 0xA5;
    return 1;
}

static const uint8_t media_vid[16] = {0};

const uint8_t *aacs_get_vid(void *aacs) { return media_vid; }

static int stream;

void *bdplus_init(const char *root, const char *device, const uint8_t *vid) {
#ifdef BDPLUS_FAIL
    return NULL;
#else
    return &stream;
#endif
}
void *bdplus_m2ts(void *bdplus, uint32_t clip_id) { return &stream; }
int bdplus_seek(void *st, uint64_t pos) { return 0; }
int bdplus_fixup(void *st, int len, uint8_t *buf) { return 0; }
int bdplus_m2ts_close(void *st) { return 0; }
