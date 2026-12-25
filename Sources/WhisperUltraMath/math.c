#include "WhisperUltraMath.h"
#include <arm_neon.h>

void wu_widen_f16(const void *in, float *out, long n) {
    const __fp16 *p = in;
    for (long i = 0; i < n; i++) out[i] = p[i];
}

static inline float sum(float16x8_t a, float16x8_t b, float16x8_t c, float16x8_t d) {
    float32x4_t s = vaddq_f32(vcvt_f32_f16(vget_low_f16(a)), vcvt_high_f32_f16(a));
    s = vaddq_f32(s, vaddq_f32(vcvt_f32_f16(vget_low_f16(b)), vcvt_high_f32_f16(b)));
    s = vaddq_f32(s, vaddq_f32(vcvt_f32_f16(vget_low_f16(c)), vcvt_high_f32_f16(c)));
    s = vaddq_f32(s, vaddq_f32(vcvt_f32_f16(vget_low_f16(d)), vcvt_high_f32_f16(d)));
    return vaddvq_f32(s);
}

void wu_gemv_f16(const void *W, const float *x, const void *b, float *y, long rows, long cols, int add) {
    __fp16 v[2048];
    if (cols > 2048) return;
    for (long i = 0; i < cols; i++) v[i] = x[i];
    const __fp16 *bias = b, *w = W;
    for (long r = 0; r < rows; r++, w += cols) {
        float16x8_t s0 = vdupq_n_f16(0), s1 = s0, s2 = s0, s3 = s0;
        for (long i = 0; i < cols; i += 32) {
            s0 = vfmaq_f16(s0, vld1q_f16(w + i), vld1q_f16(v + i));
            s1 = vfmaq_f16(s1, vld1q_f16(w + i + 8), vld1q_f16(v + i + 8));
            s2 = vfmaq_f16(s2, vld1q_f16(w + i + 16), vld1q_f16(v + i + 16));
            s3 = vfmaq_f16(s3, vld1q_f16(w + i + 24), vld1q_f16(v + i + 24));
        }
        y[r] = sum(s0, s1, s2, s3) + (add ? y[r] : 0) + (bias ? bias[r] : 0);
    }
}
