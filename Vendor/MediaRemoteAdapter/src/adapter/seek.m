// Copyright (c) 2025 Jonas van den Berg
// This file is licensed under the BSD 3-Clause License.

#include "private/MediaRemote.h"
#include <limits.h>
#include <math.h>

#import <Foundation/Foundation.h>

#import "MediaRemoteAdapter.h"
#import "adapter/env.h"
#import "adapter/globals.h"
#import "adapter/now_playing.h"
#import "adapter/noch_guard.h"
#import "utility/helpers.h"

void adapter_seek(long position) {

    if (position < 0) {
        failf(@"Negative values are not allowed: %d", position);
    }

    NSDictionary *verified = noch_validateExpectedSource(24);
    double seconds = position / 1000000.0;
    if (verified) {
        NSNumber *duration = verified[kMRADuration];
        if (![duration isKindOfClass:NSNumber.class] || !isfinite(duration.doubleValue) || duration.doubleValue <= 0)
            fail(@"The source has no known seekable duration");
        seconds = fmin(seconds, duration.doubleValue);
    }
    if (!g_mediaRemote.setElapsedTime) fail(@"Seeking is unavailable on this system");
    g_mediaRemote.setElapsedTime(seconds);

    waitForCommandCompletion();
}

static inline long seek_0_position() {
    return getEnvFuncParamLongSafe(@"adapter_seek", 0, @"position");
}

void adapter_seek_env() { adapter_seek(seek_0_position()); }
