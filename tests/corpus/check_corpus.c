/* quirc -- QR-code recognition library
 * Regression corpus checker.
 *
 * Loads every image named in a manifest, runs the full identify+decode
 * pipeline (retrying flipped, as the demos do), and verifies the
 * expected payload appears among the decoded codes. Exits non-zero if
 * any expected payload is missing.
 *
 * Usage: check_corpus <manifest> <image-dir>
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <quirc.h>

#include "dbgutil.h"

static int decode_image(struct quirc *q, const char *path,
			const char *expected)
{
	int i, n;
	int found = 0;

	if (load_png(q, path) < 0) {
		fprintf(stderr, "  %s: failed to load\n", path);
		return -1;
	}

	quirc_end(q);
	n = quirc_count(q);

	for (i = 0; i < n && !found; i++) {
		struct quirc_code code;
		struct quirc_data data;
		quirc_decode_error_t err;

		quirc_extract(q, i, &code);
		err = quirc_decode(&code, &data);
		if (err == QUIRC_ERROR_DATA_ECC) {
			quirc_flip(&code);
			err = quirc_decode(&code, &data);
		}
		if (err)
			continue;

		if ((int)strlen(expected) == data.payload_len &&
		    memcmp(expected, data.payload, data.payload_len) == 0)
			found = 1;
	}

	return found ? 0 : 1;
}

int main(int argc, char **argv)
{
	FILE *mf;
	char line[4096];
	const char *manifest, *image_dir;
	struct quirc *q;
	int total = 0, ok = 0;

	if (argc != 3) {
		fprintf(stderr, "Usage: %s <manifest> <image-dir>\n", argv[0]);
		return 2;
	}
	manifest = argv[1];
	image_dir = argv[2];

	mf = fopen(manifest, "r");
	if (!mf) {
		perror(manifest);
		return 2;
	}

	q = quirc_new();
	if (!q) {
		perror("quirc_new");
		fclose(mf);
		return 2;
	}

	printf("Corpus check (%s):\n", manifest);

	while (fgets(line, sizeof(line), mf)) {
		char *tab, *payload, path[4096];
		size_t len = strlen(line);
		int r;

		if (line[0] == '#' || line[0] == '\n')
			continue;
		while (len && (line[len - 1] == '\n' || line[len - 1] == '\r'))
			line[--len] = 0;

		tab = strchr(line, '\t');
		if (!tab)
			continue;
		*tab = 0;
		payload = tab + 1;

		snprintf(path, sizeof(path), "%s/%s", image_dir, line);
		total++;

		r = decode_image(q, path, payload);
		if (r == 0) {
			ok++;
			printf("  ok    %-20s\n", line);
		} else {
			printf("  FAIL  %-20s (expected \"%s\")\n",
			       line, payload);
		}
	}

	quirc_destroy(q);
	fclose(mf);

	printf("\n%d/%d images decoded to the expected payload\n", ok, total);

	if (total == 0) {
		fprintf(stderr, "error: empty corpus\n");
		return 2;
	}
	return (ok == total) ? 0 : 1;
}
