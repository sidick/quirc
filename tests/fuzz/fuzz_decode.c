/* quirc -- QR-code recognition library
 * Fuzz harness for the decode stage.
 *
 * Interprets the fuzz input as a struct quirc_code (grid size + cell
 * bitmap) and runs quirc_decode and quirc_flip on it. Targets the
 * Reed-Solomon / format / payload parsing without going through image
 * identification, so the fuzzer reaches deep decode paths quickly.
 *
 * Build with: make fuzz_decode CC=clang
 * (or see the fuzz target in the Makefile for the exact clang command).
 */

#include <stdint.h>
#include <string.h>

#include "quirc.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
	struct quirc_code code;
	struct quirc_data out;

	if (size < 1)
		return 0;

	memset(&code, 0, sizeof(code));

	/* First byte picks a grid size; the rest seeds the cell bitmap.
	 * Bias toward valid sizes (17..177, congruent to 17 mod 4) so a
	 * good fraction of inputs reach the ECC and payload decoders,
	 * while still occasionally exercising the size-validation guards.
	 */
	code.size = data[0];
	if (code.size > QUIRC_MAX_GRID_SIZE)
		code.size = data[0] % (QUIRC_MAX_GRID_SIZE + 1);

	{
		size_t n = size - 1;
		if (n > sizeof(code.cell_bitmap))
			n = sizeof(code.cell_bitmap);
		memcpy(code.cell_bitmap, data + 1, n);
	}

	quirc_decode(&code, &out);

	/* quirc_flip must be safe on whatever size we set, then decode
	 * again (mirror-image path).
	 */
	quirc_flip(&code);
	quirc_decode(&code, &out);

	return 0;
}
