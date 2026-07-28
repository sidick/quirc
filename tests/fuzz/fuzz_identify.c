/* quirc -- QR-code recognition library
 * Fuzz harness for the full pipeline.
 *
 * Interprets the fuzz input as image dimensions followed by grayscale
 * pixel data, then runs the complete quirc_begin/end/extract/decode
 * pipeline. Exercises thresholding, flood-fill, capstone detection,
 * perspective setup and the decoder together.
 *
 * Build with: make fuzz_identify CC=clang
 * (or see the fuzz target in the Makefile for the exact clang command).
 */

#include <stdint.h>
#include <string.h>

#include "quirc.h"

/* Bound the image so the fuzzer stays fast and memory-light while still
 * covering multi-capstone layouts.
 */
#define MAX_DIM 256

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
	struct quirc *q;
	uint8_t *image;
	int w, h;
	size_t npix;
	int i, n;

	/* Two bytes of width, two of height, remainder is pixel data. */
	if (size < 4)
		return 0;

	w = (data[0] | (data[1] << 8)) % MAX_DIM + 1;
	h = (data[2] | (data[3] << 8)) % MAX_DIM + 1;
	data += 4;
	size -= 4;

	q = quirc_new();
	if (!q)
		return 0;

	if (quirc_resize(q, w, h) < 0) {
		quirc_destroy(q);
		return 0;
	}

	image = quirc_begin(q, &w, &h);
	npix = (size_t)w * (size_t)h;

	/* Tile the fuzz bytes across the image buffer (never read OOB). */
	if (size > 0) {
		size_t off = 0;
		while (off < npix) {
			size_t chunk = npix - off;
			if (chunk > size)
				chunk = size;
			memcpy(image + off, data, chunk);
			off += chunk;
		}
	} else {
		memset(image, 0, npix);
	}

	quirc_end(q);

	n = quirc_count(q);
	for (i = 0; i < n; i++) {
		struct quirc_code code;
		struct quirc_data out;

		quirc_extract(q, i, &code);
		if (quirc_decode(&code, &out) == QUIRC_ERROR_DATA_ECC) {
			quirc_flip(&code);
			quirc_decode(&code, &out);
		}
	}

	quirc_destroy(q);
	return 0;
}
