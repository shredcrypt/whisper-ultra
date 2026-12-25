#pragma once
/// y = W x + b, with W (rows x cols, row by row) and b in 16-bit floats. `cols` must be a multiple of 32.
/// `add`: keep what is already in y instead of starting from b (b may then be NULL).
void wu_gemv_f16(const void *W, const float *x, const void *b, float *y, long rows, long cols, int add);
/// Widens 16-bit floats.
void wu_widen_f16(const void *in, float *out, long n);
