// Dekodiert einen MVC-Annex-B-Strom mit edge264 und schreibt Side-by-Side-YUV420p (links|rechts) nach stdout.
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "edge264.h"

static long frames, mono;

static void put_plane(const uint8_t *l, const uint8_t *r, int stride, int x0, int y0, int w, int h) {
	uint8_t *row = malloc(2 * w);
	for (int y = y0; y < y0 + h; y++) {
		memcpy(row, l + y * stride + x0, w);
		if (r) memcpy(row + w, r + y * stride + x0, w);
		else memset(row + w, 128, w);
		fwrite(row, 1, 2 * w, stdout);
	}
	free(row);
}

static void emit(const Edge264Frame *f) {
	// width_Y/height_Y und samples sind laut edge264-Doku bereits zugeschnitten
	int top = 0, left = 0, w = f->width_Y, h = f->height_Y;
	if (!f->samples_mvc[0]) mono++;
	if (frames == 0) fprintf(stderr, "Format: %dx%d pro Auge -> %dx%d SBS\n", w, h, 2 * w, h);
	put_plane(f->samples[0], f->samples_mvc[0], f->stride_Y, left, top, w, h);
	for (int c = 1; c < 3; c++)
		put_plane(f->samples[c], f->samples_mvc[c], f->stride_C, left / 2, top / 2, w / 2, h / 2);
	frames++;
	if (frames % 50 == 0) fprintf(stderr, "  %ld Bilder\n", frames);
}

static long errs;

// Dekodiert alle vollständigen NAL-Einheiten in [nal, end) – nal zeigt hinter einen Startcode,
// end auf den nächsten Startcode bzw. das Datenende. final=1 leert danach den Decoder.
static void decode_span(Edge264Decoder *dec, const uint8_t *nal, const uint8_t *end, int final) {
	Edge264Frame f;
	while (nal < end) {
		const uint8_t *next = edge264_find_start_code(nal, end, 0);
		int res;
		while ((res = edge264_decode_NAL(dec, nal, next, NULL, NULL)) == ENOBUFS)
			while (!edge264_get_frame(dec, &f, 0)) emit(&f);   // Platz schaffen, dann nochmal
		if (res == EBADMSG || res == ENOTSUP) errs++;
		while (!edge264_get_frame(dec, &f, 0)) emit(&f);
		nal = next < end ? next + 3 : end;
	}
	if (final) {   // leeres NAL: alle gepufferten Bilder ausgeben
		while (edge264_decode_NAL(dec, end, end, NULL, NULL) == ENOBUFS)
			while (!edge264_get_frame(dec, &f, 0)) emit(&f);
		while (!edge264_get_frame(dec, &f, 0)) emit(&f);
	}
}

int main(int argc, char **argv) {
	if (argc != 2) {
		fprintf(stderr, "Aufruf: %s <mvc.264|-> > ausgabe.yuv   (\"-\" liest von stdin)\n", argv[0]);
		return 1;
	}
	int fd = strcmp(argv[1], "-") ? open(argv[1], O_RDONLY) : 0;
	if (fd < 0) { perror(argv[1]); return 1; }
	Edge264Settings s = {0};
	// Standard: 1 Thread. Mehr Threads hängen beim Flush (edge264-Bug) und dürfen den
	// Eingabepuffer erst nach Rückkehr freigeben, was hier beim Streamen nicht garantiert ist.
	s.n_threads = getenv("MVC_THREADS") ? atoi(getenv("MVC_THREADS")) : 1;
	Edge264Decoder *dec;
	if (edge264_open(&dec, &s)) { fprintf(stderr, "edge264_open fehlgeschlagen\n"); return 1; }

	size_t cap = 8 << 20, len = 0;
	uint8_t *buf = malloc(cap);
	int started = 0;
	while (1) {
		if (len == cap) buf = realloc(buf, cap *= 2);   // nur bei riesigen NALs
		ssize_t r = read(fd, buf + len, cap - len);
		if (r < 0) { perror("read"); break; }
		len += r;
		const uint8_t *end = buf + len;
		if (!started) {   // bis zum ersten Startcode vorspulen
			const uint8_t *sc = edge264_find_start_code(buf, end, 0);
			if (sc >= end) { if (r == 0) break; continue; }
			started = 1;
			memmove(buf, sc, end - sc); len = end - sc; end = buf + len;
		}
		if (r == 0) { decode_span(dec, buf + 3, end, 1); break; }
		// alles bis zum letzten vollständigen Startcode dekodieren, Rest behalten
		const uint8_t *last = buf, *p = buf;
		while ((p = edge264_find_start_code(p + 3, end, 0)) < end) last = p;
		if (last == buf) continue;
		decode_span(dec, buf + 3, last, 0);
		memmove(buf, last, end - last);
		len = end - last;
	}
	edge264_close(&dec);
	free(buf);
	fprintf(stderr, "%ld Bilder ausgegeben, davon %ld ohne zweite Ansicht, %ld NAL-Fehler/nicht unterstützt\n", frames, mono, errs);
	return 0;
}
