// Private playback probe. Render through libmpv, never through the fixture generator.
#include <Libmpv/client.h>
#include <Libmpv/render.h>
#include <CommonCrypto/CommonDigest.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void check(int status) {
    if (status < 0) {
        fprintf(stderr, "mpv: %s\n", mpv_error_string(status));
        exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc != 4) return 2;
    mpv_handle *mpv = mpv_create();
    if (!mpv) return 1;
    const int uhd = !strcmp(argv[2], "uhd");
    const int surround = !strcmp(argv[2], "surround");
    const int video = uhd || !strcmp(argv[2], "video");
    check(mpv_set_option_string(mpv, "config", "no"));
    check(mpv_set_option_string(mpv, "load-scripts", "no"));
    check(mpv_set_option_string(mpv, "hwdec", uhd ? "videotoolbox-copy" : "no"));
    check(mpv_set_option_string(mpv, "sub-auto", "no"));
    check(mpv_set_option_string(mpv, "sid", "no"));
    check(mpv_set_option_string(mpv, "audio-display", "no"));
    check(mpv_set_option_string(mpv, "vd-lavc-threads", "2"));
    if (video) {
        // Full-resolution CPU readback and hashing can take longer than one
        // display interval. This test compares content, not real-time pacing.
        if (uhd) check(mpv_set_option_string(mpv, "speed", "0.125"));
        check(mpv_set_option_string(mpv, "vo", "libmpv"));
        check(mpv_set_option_string(mpv, "aid", "no"));
        check(mpv_set_option_string(mpv, "framedrop", "no"));
        check(mpv_set_option_string(mpv, "osd-level", "0"));
    } else {
        check(mpv_set_option_string(mpv, "vid", "no"));
        check(mpv_set_option_string(mpv, "aid", surround ? "1" : argv[2]));
        check(mpv_set_option_string(mpv, "ao", "pcm"));
        check(mpv_set_option_string(mpv, "ao-pcm-file", argv[3]));
        check(mpv_set_option_string(mpv, "ao-pcm-waveheader", "no"));
        check(mpv_set_option_string(mpv, "audio-format", "s16"));
        check(mpv_set_option_string(mpv, "audio-channels", surround ? "5.1" : "stereo"));
    }
    check(mpv_initialize(mpv));
    mpv_render_context *ctx = NULL;
    FILE *frames = NULL;
    if (video) {
        mpv_render_param init[] = {{MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_SW}, {0}};
        check(mpv_render_context_create(&ctx, mpv, init));
        frames = fopen(argv[3], "wb");
        if (!frames) return 1;
    }
    if (uhd) check(mpv_observe_property(mpv, 1, "hwdec-current", MPV_FORMAT_STRING));
    const char *args[] = {"loadfile", argv[1], NULL};
    check(mpv_command_async(mpv, 1, args));
    int size[] = {uhd ? 3840 : 320, uhd ? 2160 : 180};
    size_t stride = size[0] * 4;
    const size_t bytes = stride * size[1];
    unsigned char *pixels = NULL;
    if (video && posix_memalign((void **)&pixels, 64, bytes)) return 1;
    mpv_render_param params[] = {{MPV_RENDER_PARAM_SW_SIZE, size}, {MPV_RENDER_PARAM_SW_FORMAT, "bgr0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride}, {MPV_RENDER_PARAM_SW_POINTER, pixels}, {0}};
    int ok = 0, hardware = 0;
    for (;;) {
        if (ctx && (mpv_render_context_update(ctx) & MPV_RENDER_UPDATE_FRAME)) {
            mpv_render_frame_info info = {0};
            check(mpv_render_context_get_info(ctx, (mpv_render_param){MPV_RENDER_PARAM_NEXT_FRAME_INFO, &info}));
            const int present = (info.flags & MPV_RENDER_FRAME_INFO_PRESENT) &&
                                !(info.flags & MPV_RENDER_FRAME_INFO_REDRAW);
            check(mpv_render_context_render(ctx, params));
            if (present) {
                // Ignore undefined padding, compare every rendered colour component.
                for (size_t i = 3; i < bytes; i += 4) pixels[i] = 0;
                if (uhd) {
                    // Store only the ordered frame digests, not 796 MB of uncompressed data.
                    unsigned char sha[CC_SHA256_DIGEST_LENGTH];
                    if (!CC_SHA256(pixels, (CC_LONG)bytes, sha) ||
                        fwrite(sha, 1, sizeof sha, frames) != sizeof sha) return 1;
                } else if (fwrite(pixels, 1, bytes, frames) != bytes) return 1;
            }
        }
        mpv_event *ev = mpv_wait_event(mpv, 0.002);
        // The decoder may be torn down while the final frame is still queued.
        // Observe the active decoder rather than sampling after presentation.
        if (uhd && ev->event_id == MPV_EVENT_PROPERTY_CHANGE && ev->reply_userdata == 1) {
            mpv_event_property *prop = ev->data;
            if (prop->format == MPV_FORMAT_STRING && prop->data) {
                const char *name = *(char **)prop->data;
                if (!name || strcmp(name, "videotoolbox-copy")) {
                    fprintf(stderr, "Unexpected decoder: %s\n", name ? name : "none");
                    return 1;
                }
                hardware = 1;
            }
        }
        if (ev->event_id == MPV_EVENT_COMMAND_REPLY) check(ev->error);
        if (ev->event_id == MPV_EVENT_SHUTDOWN) break;
        if (ev->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = ev->data;
            ok = end->reason == MPV_END_FILE_REASON_EOF;
            break;
        }
    }
    if (frames && fclose(frames)) return 1;
    if (ctx) mpv_render_context_free(ctx);
    free(pixels);
    mpv_terminate_destroy(mpv);
    return ok && (!uhd || hardware) ? 0 : 1;
}
