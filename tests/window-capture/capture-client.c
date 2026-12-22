// Test client for the window-capture plugin: captures the toplevel with a given
// app_id through ext-image-copy-capture-v1 into shm buffers.
//
//   capture-client <app_id> frames <N>   capture N frames, exit 0
//   capture-client <app_id> stream       capture until the session stops
//   capture-client <app_id> two <N>      two sessions on the same window, N frames each
//
// Prints "READY <session> <w>x<h> red=<pixels with red>200>", "FAILED <reason>",
// "STOPPED <session>"; exits 0 when every session got its frames or stopped.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <wayland-client.h>
#include "ext-foreign-toplevel-list-v1-client-protocol.h"
#include "ext-image-capture-source-v1-client-protocol.h"
#include "ext-image-copy-capture-v1-client-protocol.h"

static struct wl_shm *shm;
static struct ext_foreign_toplevel_list_v1 *list;
static struct ext_foreign_toplevel_image_capture_source_manager_v1 *src_mgr;
static struct ext_image_copy_capture_manager_v1 *cap_mgr;
static const char *want_app_id;
static struct ext_foreign_toplevel_handle_v1 *target;

struct sess {
	int id;
	struct ext_image_copy_capture_session_v1 *session;
	uint32_t w, h, fmt;
	int have_fmt, need_realloc, stopped, frames_left, frames_done;
	struct wl_buffer *buf;
	void *data;
	size_t size;
	struct ext_image_copy_capture_frame_v1 *frame;
};

static void capture_next(struct sess *s);

/* ---- toplevel list ---- */
static void th_closed(void *d, struct ext_foreign_toplevel_handle_v1 *h) {}
static void th_done(void *d, struct ext_foreign_toplevel_handle_v1 *h) {}
static void th_title(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *t) {}
static void th_app_id(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *a) {
	if (!target && strcmp(a, want_app_id) == 0) target = h;
}
static void th_identifier(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *i) {}
static const struct ext_foreign_toplevel_handle_v1_listener th_listener = {
	.closed = th_closed, .done = th_done, .title = th_title,
	.app_id = th_app_id, .identifier = th_identifier,
};
static void tl_toplevel(void *d, struct ext_foreign_toplevel_list_v1 *l,
		struct ext_foreign_toplevel_handle_v1 *h) {
	ext_foreign_toplevel_handle_v1_add_listener(h, &th_listener, NULL);
}
static void tl_finished(void *d, struct ext_foreign_toplevel_list_v1 *l) {}
static const struct ext_foreign_toplevel_list_v1_listener tl_listener = {
	.toplevel = tl_toplevel, .finished = tl_finished,
};

/* ---- buffers ---- */
static void alloc_buffer(struct sess *s) {
	if (s->buf) { wl_buffer_destroy(s->buf); munmap(s->data, s->size); s->buf = NULL; }
	uint32_t stride = s->w * 4;
	s->size = (size_t)stride * s->h;
	int fd = memfd_create("wc", 0);
	if (ftruncate(fd, s->size) < 0) { perror("ftruncate"); exit(2); }
	s->data = mmap(NULL, s->size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, s->size);
	s->buf = wl_shm_pool_create_buffer(pool, 0, s->w, s->h, stride, s->fmt);
	wl_shm_pool_destroy(pool);
	close(fd);
}

/* ---- frame ---- */
static void fr_transform(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t t) {}
static void fr_damage(void *d, struct ext_image_copy_capture_frame_v1 *f,
		int32_t x, int32_t y, int32_t w, int32_t h) {}
static void fr_time(void *d, struct ext_image_copy_capture_frame_v1 *f,
		uint32_t a, uint32_t b, uint32_t c) {}
static void fr_ready(void *d, struct ext_image_copy_capture_frame_v1 *f) {
	struct sess *s = d;
	size_t red = 0;
	uint32_t sum = 0;
	uint8_t *p = s->data;
	for (size_t i = 0; i + 3 < s->size; i += 4) { /* little-endian xRGB: B G R x */
		if (p[i + 2] > 200 && p[i] < 120) red++;
		sum = sum * 31 + p[i + 1];
	}
	printf("READY %d %ux%u red=%zu sum=%08x\n", s->id, s->w, s->h, red, sum);
	const char *dump = getenv("WC_DUMP"); /* optional: last frame as PPM */
	if (dump) {
		FILE *f = fopen(dump, "wb");
		if (f) {
			fprintf(f, "P6\n%u %u\n255\n", s->w, s->h);
			for (size_t i = 0; i + 3 < s->size; i += 4) {
				uint8_t rgb[3] = { p[i + 2], p[i + 1], p[i] };
				fwrite(rgb, 1, 3, f);
			}
			fclose(f);
		}
	}
	fflush(stdout);
	ext_image_copy_capture_frame_v1_destroy(f);
	s->frame = NULL;
	s->frames_done++;
	if (s->frames_left > 0) s->frames_left--;
	if (s->frames_left != 0) capture_next(s);
}
static void fr_failed(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t reason) {
	struct sess *s = d;
	printf("FAILED %d reason=%u\n", s->id, reason);
	fflush(stdout);
	ext_image_copy_capture_frame_v1_destroy(f);
	s->frame = NULL;
	/* buffer_constraints: retry with the buffer from the latest "done" */
	if (reason != EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_STOPPED)
		capture_next(s);
}
static const struct ext_image_copy_capture_frame_v1_listener fr_listener = {
	.transform = fr_transform, .damage = fr_damage, .presentation_time = fr_time,
	.ready = fr_ready, .failed = fr_failed,
};

static void capture_next(struct sess *s) {
	if (s->stopped || s->frame) return;
	if (s->need_realloc) { s->need_realloc = 0; alloc_buffer(s); }
	if (!s->buf) return;
	s->frame = ext_image_copy_capture_session_v1_create_frame(s->session);
	ext_image_copy_capture_frame_v1_add_listener(s->frame, &fr_listener, s);
	ext_image_copy_capture_frame_v1_attach_buffer(s->frame, s->buf);
	ext_image_copy_capture_frame_v1_damage_buffer(s->frame, 0, 0, s->w, s->h);
	ext_image_copy_capture_frame_v1_capture(s->frame);
}

/* ---- session ---- */
static void se_size(void *d, struct ext_image_copy_capture_session_v1 *x, uint32_t w, uint32_t h) {
	struct sess *s = d; s->w = w; s->h = h;
}
static void se_shm(void *d, struct ext_image_copy_capture_session_v1 *x, uint32_t f) {
	struct sess *s = d;
	if (!s->have_fmt || f == WL_SHM_FORMAT_XRGB8888 || f == WL_SHM_FORMAT_ARGB8888) {
		s->fmt = f; s->have_fmt = 1;
	}
}
static void se_dev(void *d, struct ext_image_copy_capture_session_v1 *x, struct wl_array *a) {}
static void se_dmabuf(void *d, struct ext_image_copy_capture_session_v1 *x, uint32_t f,
		struct wl_array *m) {}
static void se_done(void *d, struct ext_image_copy_capture_session_v1 *x) {
	struct sess *s = d;
	printf("CONSTRAINTS %d %ux%u shm=0x%x\n", s->id, s->w, s->h, s->fmt);
	fflush(stdout);
	if (!s->have_fmt || !s->w || !s->h) { printf("FAILED %d no-shm\n", s->id); exit(3); }
	if (s->frame) { s->need_realloc = 1; return; } /* old buffer still attached */
	alloc_buffer(s);
	capture_next(s);
}
static void se_stopped(void *d, struct ext_image_copy_capture_session_v1 *x) {
	struct sess *s = d;
	printf("STOPPED %d\n", s->id);
	fflush(stdout);
	s->stopped = 1;
}
static const struct ext_image_copy_capture_session_v1_listener se_listener = {
	.buffer_size = se_size, .shm_format = se_shm, .dmabuf_device = se_dev,
	.dmabuf_format = se_dmabuf, .done = se_done, .stopped = se_stopped,
};

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
	if (!strcmp(iface, wl_shm_interface.name))
		shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, ext_foreign_toplevel_list_v1_interface.name))
		list = wl_registry_bind(r, name, &ext_foreign_toplevel_list_v1_interface, 1);
	else if (!strcmp(iface, ext_foreign_toplevel_image_capture_source_manager_v1_interface.name))
		src_mgr = wl_registry_bind(r, name,
			&ext_foreign_toplevel_image_capture_source_manager_v1_interface, 1);
	else if (!strcmp(iface, ext_image_copy_capture_manager_v1_interface.name))
		cap_mgr = wl_registry_bind(r, name, &ext_image_copy_capture_manager_v1_interface, 1);
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener reg_listener = { reg_global, reg_remove };

int main(int argc, char **argv) {
	if (argc < 3) { fprintf(stderr, "usage: %s app_id frames|stream|two [N]\n", argv[0]); return 2; }
	want_app_id = argv[1];
	const char *mode = argv[2];
	int n = argc > 3 ? atoi(argv[3]) : -1;
	alarm(20);

	struct wl_display *dpy = wl_display_connect(NULL);
	if (!dpy) { fprintf(stderr, "no display\n"); return 2; }
	struct wl_registry *reg = wl_display_get_registry(dpy);
	wl_registry_add_listener(reg, &reg_listener, NULL);
	wl_display_roundtrip(dpy);
	if (!shm || !list || !src_mgr || !cap_mgr) {
		printf("MISSING shm=%d list=%d src_mgr=%d cap_mgr=%d\n", !!shm, !!list, !!src_mgr, !!cap_mgr);
		return 1;
	}
	ext_foreign_toplevel_list_v1_add_listener(list, &tl_listener, NULL);
	wl_display_roundtrip(dpy);
	wl_display_roundtrip(dpy);
	if (!target) { printf("NO-TOPLEVEL %s\n", want_app_id); return 1; }

	int nsess = !strcmp(mode, "two") ? 2 : 1;
	struct sess s[2] = {0};
	for (int i = 0; i < nsess; i++) {
		s[i].id = i;
		s[i].frames_left = !strcmp(mode, "stream") ? -1 : n;
		struct ext_image_capture_source_v1 *src =
			ext_foreign_toplevel_image_capture_source_manager_v1_create_source(src_mgr, target);
		s[i].session = ext_image_copy_capture_manager_v1_create_session(cap_mgr, src, 0);
		ext_image_copy_capture_session_v1_add_listener(s[i].session, &se_listener, &s[i]);
	}

	for (;;) {
		int finished = 1;
		for (int i = 0; i < nsess; i++)
			if (!s[i].stopped && s[i].frames_left != 0) finished = 0;
		if (finished) break;
		if (wl_display_dispatch(dpy) < 0) { printf("DISCONNECTED\n"); return 1; }
	}
	return 0;
}
