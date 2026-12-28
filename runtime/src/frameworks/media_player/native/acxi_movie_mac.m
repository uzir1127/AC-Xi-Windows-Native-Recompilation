// ACXi macOS port: AVFoundation implementation of acxi_movie.h.
// SPDX-License-Identifier: MPL-2.0
// Software decode to CPU RGBA8 / interleaved s16le PCM, same contract as the
// Media Foundation version. AVAssetReader needs a URL, so the MP4 bytes are
// copied to a private temporary file that is removed on close.
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "acxi_movie.h"

struct AcxiMovie {
    AcxiMovieInfo info;
    char path[1024];
    AVAssetReader *reader;
    AVAssetReaderTrackOutput *video, *audio;
    CMSampleBufferRef pending_video, pending_audio;
    int video_done, audio_done;
    uint8_t *buffer;
    size_t buffer_size;
    char error[256];
};

static int64_t to_100ns(CMTime t) {
    if (!CMTIME_IS_NUMERIC(t)) return 0;
    return (int64_t)(CMTimeGetSeconds(t) * 10000000.0);
}

static void set_error(char *dst, size_t size, const char *msg) {
    if (dst && size) snprintf(dst, size, "%s", msg);
}

static uint8_t *ensure(AcxiMovie *m, size_t bytes) {
    if (bytes > m->buffer_size) {
        uint8_t *grown = realloc(m->buffer, bytes);
        if (!grown) return NULL;
        m->buffer = grown;
        m->buffer_size = bytes;
    }
    return m->buffer;
}

AcxiMovie *acxi_movie_open(const void *mp4, size_t bytes, char *error, size_t error_size) {
    @autoreleasepool {
        AcxiMovie *m = calloc(1, sizeof *m);
        if (!m) { set_error(error, error_size, "Out of memory"); return NULL; }
        snprintf(m->path, sizeof m->path, "%s/acxi_movie_XXXXXX.mp4",
                 NSTemporaryDirectory().UTF8String);
        int fd = mkstemps(m->path, 4);
        if (fd < 0 || write(fd, mp4, bytes) != (ssize_t)bytes) {
            if (fd >= 0) { close(fd); unlink(m->path); }
            set_error(error, error_size, "Could not write temporary movie file");
            free(m);
            return NULL;
        }
        close(fd);

        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:m->path]];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        NSError *err = nil;
        AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&err];
        if (!reader) {
            set_error(error, error_size, err ? err.localizedDescription.UTF8String : "AVAssetReader failed");
            unlink(m->path); free(m); return NULL;
        }
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        AVAssetTrack *vt = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        AVAssetTrack *at = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
        #pragma clang diagnostic pop
        if (vt) {
            NSDictionary *vs = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA) };
            m->video = [[AVAssetReaderTrackOutput alloc] initWithTrack:vt outputSettings:vs];
            m->video.alwaysCopiesSampleData = NO;
            [reader addOutput:m->video];
            CGSize size = vt.naturalSize;
            m->info.width = (uint32_t)size.width;
            m->info.height = (uint32_t)size.height;
            float fps = vt.nominalFrameRate > 0 ? vt.nominalFrameRate : 30.0f;
            m->info.frame_rate_num = (uint32_t)(fps * 1000.0f + 0.5f);
            m->info.frame_rate_den = 1000;
        } else {
            m->video_done = 1;
        }
        if (at) {
            uint32_t rate = 44100, channels = 2;
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Wdeprecated-declarations"
            CMFormatDescriptionRef fd0 = (__bridge CMFormatDescriptionRef)at.formatDescriptions.firstObject;
            #pragma clang diagnostic pop
            if (fd0) {
                const AudioStreamBasicDescription *asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd0);
                if (asbd && asbd->mSampleRate > 0) rate = (uint32_t)asbd->mSampleRate;
                if (asbd && asbd->mChannelsPerFrame > 0) channels = asbd->mChannelsPerFrame;
            }
            NSDictionary *as = @{
                AVFormatIDKey: @(kAudioFormatLinearPCM),
                AVSampleRateKey: @(rate),
                AVNumberOfChannelsKey: @(channels),
                AVLinearPCMBitDepthKey: @16,
                AVLinearPCMIsFloatKey: @NO,
                AVLinearPCMIsBigEndianKey: @NO,
                AVLinearPCMIsNonInterleaved: @NO,
            };
            m->audio = [[AVAssetReaderTrackOutput alloc] initWithTrack:at outputSettings:as];
            [reader addOutput:m->audio];
            m->info.audio_sample_rate = rate;
            m->info.audio_channels = channels;
            m->info.audio_bits = 16;
        } else {
            m->audio_done = 1;
        }
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        m->info.duration_100ns = to_100ns(asset.duration);
        #pragma clang diagnostic pop
        if (![reader startReading]) {
            set_error(error, error_size, reader.error ? reader.error.localizedDescription.UTF8String : "startReading failed");
            unlink(m->path); free(m); return NULL;
        }
        m->reader = reader;
        return m;
    }
}

const AcxiMovieInfo *acxi_movie_info(const AcxiMovie *movie) { return &movie->info; }
const char *acxi_movie_error(const AcxiMovie *movie) { return movie->error; }

static void refill(AcxiMovie *m) {
    if (!m->video_done && !m->pending_video) {
        m->pending_video = [m->video copyNextSampleBuffer];
        if (!m->pending_video) m->video_done = 1;
    }
    if (!m->audio_done && !m->pending_audio) {
        m->pending_audio = [m->audio copyNextSampleBuffer];
        if (!m->pending_audio) m->audio_done = 1;
    }
}

static int emit_video(AcxiMovie *m, CMSampleBufferRef sb, AcxiMovieSample *out) {
    CVImageBufferRef img = CMSampleBufferGetImageBuffer(sb);
    if (!img) return 0;
    CVPixelBufferLockBaseAddress(img, kCVPixelBufferLock_ReadOnly);
    size_t w = CVPixelBufferGetWidth(img), h = CVPixelBufferGetHeight(img);
    size_t stride = CVPixelBufferGetBytesPerRow(img);
    const uint8_t *src = CVPixelBufferGetBaseAddress(img);
    uint8_t *dst = ensure(m, w * h * 4);
    if (!dst || !src) { CVPixelBufferUnlockBaseAddress(img, kCVPixelBufferLock_ReadOnly); return -1; }
    for (size_t y = 0; y < h; y++) {
        const uint8_t *s = src + y * stride;
        uint8_t *d = dst + y * w * 4;
        for (size_t x = 0; x < w; x++, s += 4, d += 4) { d[0] = s[2]; d[1] = s[1]; d[2] = s[0]; d[3] = 255; }
    }
    CVPixelBufferUnlockBaseAddress(img, kCVPixelBufferLock_ReadOnly);
    m->info.width = (uint32_t)w; m->info.height = (uint32_t)h;
    out->kind = ACXI_MOVIE_VIDEO;
    out->pts_100ns = to_100ns(CMSampleBufferGetPresentationTimeStamp(sb));
    out->duration_100ns = to_100ns(CMSampleBufferGetDuration(sb));
    out->data = dst; out->bytes = w * h * 4;
    return 1;
}

static int emit_audio(AcxiMovie *m, CMSampleBufferRef sb, AcxiMovieSample *out) {
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sb);
    if (!block) return 0;
    size_t len = CMBlockBufferGetDataLength(block);
    uint8_t *dst = ensure(m, len);
    if (!dst || CMBlockBufferCopyDataBytes(block, 0, len, dst) != kCMBlockBufferNoErr) return -1;
    out->kind = ACXI_MOVIE_AUDIO;
    out->pts_100ns = to_100ns(CMSampleBufferGetPresentationTimeStamp(sb));
    out->duration_100ns = to_100ns(CMSampleBufferGetDuration(sb));
    out->data = dst; out->bytes = len;
    return 1;
}

int acxi_movie_read(AcxiMovie *m, AcxiMovieSample *out) {
    @autoreleasepool {
        for (;;) {
            refill(m);
            if (m->reader.status == AVAssetReaderStatusFailed) {
                set_error(m->error, sizeof m->error, m->reader.error.localizedDescription.UTF8String);
                return -1;
            }
            if (!m->pending_video && !m->pending_audio) return 0;
            // Emit whichever pending sample has the earlier presentation time.
            int take_video;
            if (!m->pending_audio) take_video = 1;
            else if (!m->pending_video) take_video = 0;
            else take_video = CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(m->pending_video),
                                            CMSampleBufferGetPresentationTimeStamp(m->pending_audio)) <= 0;
            CMSampleBufferRef sb = take_video ? m->pending_video : m->pending_audio;
            if (take_video) m->pending_video = NULL; else m->pending_audio = NULL;
            int r = take_video ? emit_video(m, sb, out) : emit_audio(m, sb, out);
            CFRelease(sb);
            if (r != 0) {
                if (r < 0) set_error(m->error, sizeof m->error, "Sample conversion failed");
                return r;
            }
        }
    }
}

void acxi_movie_close(AcxiMovie *m) {
    if (!m) return;
    @autoreleasepool {
        if (m->pending_video) CFRelease(m->pending_video);
        if (m->pending_audio) CFRelease(m->pending_audio);
        [m->reader cancelReading];
        m->reader = nil; m->video = nil; m->audio = nil;
    }
    unlink(m->path);
    free(m->buffer);
    free(m);
}
