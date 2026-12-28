// End4Mac's now-playing helper, adapted from StableBar's NowPlayingAdapter
// (MIT License, Copyright (c) 2026 Sebastien Graf and Steve Mendes Reis).
//
// Since macOS 15.4 MediaRemote only answers Apple's own binaries, so this
// library is never loaded by End4Mac itself: now-playing.pl loads it into
// /usr/bin/perl and calls one of the two entry points below.
//
//   watch  prints one JSON line for what's playing now, then again on every
//          change and once a second while it plays, until perl is stopped.
//   send   sends a media command (togglePlayPause, nextTrack, previousTrack,
//          skipBackward, skipForward, seek SECONDS) to the playing app.

#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <stdio.h>
#import <stdlib.h>
#import <unistd.h>

typedef void (^MRInfoBlock)(NSDictionary *info);
typedef void (^MRStringBlock)(NSString *value);
typedef void (^MRBoolBlock)(BOOL value);
typedef void (^MRIntBlock)(int32_t value);
typedef void (^MRArrayBlock)(NSArray *value);

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, MRInfoBlock);
typedef void (*MRGetStringFn)(dispatch_queue_t, MRStringBlock);
typedef void (*MRGetBoolFn)(dispatch_queue_t, MRBoolBlock);
typedef void (*MRGetIntFn)(dispatch_queue_t, MRIntBlock);
typedef void (*MRGetArrayFn)(dispatch_queue_t, MRArrayBlock);
typedef BOOL (*MRSendFn)(int32_t, CFDictionaryRef);
typedef int32_t (*MRCommandNumberFn)(id);
typedef bool (*MRCommandEnabledFn)(id);

static void *MRHandle(void) {
    static void *handle;
    if (!handle) handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    return handle;
}

static void *MRSymbol(const char *name) {
    void *handle = MRHandle();
    return handle ? dlsym(handle, name) : NULL;
}

/// A MediaRemote string constant such as `kMRMediaRemoteNowPlayingInfoTitle`.
static NSString *MRConstant(const char *name) {
    CFStringRef *value = (CFStringRef *)MRSymbol(name);
    return value && *value ? (__bridge NSString *)*value : nil;
}

static NSString *MRKey(NSString *fallback, const char *name) {
    NSString *key = MRConstant(name);
    return key ?: fallback;
}

/// Where the track is now: the elapsed time MediaRemote last gave, moved on by
/// the time since its timestamp at the playback rate.
static double MRPosition(NSDictionary *info) {
    double elapsed = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoElapsedTime", "kMRMediaRemoteNowPlayingInfoElapsedTime")] doubleValue];
    double rate = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoPlaybackRate", "kMRMediaRemoteNowPlayingInfoPlaybackRate")] doubleValue];
    id stamp = info[MRKey(@"kMRMediaRemoteNowPlayingInfoTimestamp", "kMRMediaRemoteNowPlayingInfoTimestamp")];
    double since = [stamp isKindOfClass:[NSDate class]] ? [[NSDate date] timeIntervalSinceDate:stamp] : 0;
    double duration = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoDuration", "kMRMediaRemoteNowPlayingInfoDuration")] doubleValue];
    double position = elapsed + since * rate;
    if (duration > 0) position = MIN(position, duration);
    return MAX(position, 0);
}

// MARK: - The current track's artwork

// Kept in a file named after its data, so End4Mac loads a new image only when
// it changes. MediaRemote leaves the artwork out of some updates (such as one
// that only pauses), so the last track's file is reused while the track is the same.
static NSString *gArtworkPath;
static NSString *gArtworkTrack;

static NSString *MRArtworkFile(NSData *data, NSString *track) {
    if (!data.length || data.length > 12000000) {
        return [track isEqualToString:gArtworkTrack] ? gArtworkPath : nil;
    }
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *name = [NSMutableString string];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [name appendFormat:@"%02x", digest[i]];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"end4mac-now-playing"];
    NSString *path = [folder stringByAppendingPathComponent:name];
    if (![path isEqualToString:gArtworkPath] || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        if (![data writeToFile:path atomically:YES]) return nil;
        if (gArtworkPath && ![gArtworkPath isEqualToString:path]) [[NSFileManager defaultManager] removeItemAtPath:gArtworkPath error:nil];
    }
    gArtworkPath = path;
    gArtworkTrack = track;
    return path;
}

// MARK: - watch

static dispatch_queue_t gQueue;
static NSDictionary *gInfo;
static BOOL gPlaying;
static NSString *gApp;
static int32_t gPID;
static NSArray *gCommands;
static NSString *gLastLine;
static BOOL gHasState;

static BOOL MRTakes(int32_t number) {
    MRCommandNumberFn command = (MRCommandNumberFn)MRSymbol("MRMediaRemoteCommandInfoGetCommand");
    MRCommandEnabledFn enabled = (MRCommandEnabledFn)MRSymbol("MRMediaRemoteCommandInfoGetEnabled");
    if (!command || !enabled || !gCommands) return NO;
    for (id item in gCommands) {
        if (command(item) == number && enabled(item)) return YES;
    }
    return NO;
}

static void MREmit(void) {
    NSDictionary *info = gInfo ?: @{};
    NSString *title = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoTitle", "kMRMediaRemoteNowPlayingInfoTitle")] isKindOfClass:[NSString class]]
                          ? info[MRKey(@"kMRMediaRemoteNowPlayingInfoTitle", "kMRMediaRemoteNowPlayingInfoTitle")] : @"";
    NSString *artist = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoArtist", "kMRMediaRemoteNowPlayingInfoArtist")] isKindOfClass:[NSString class]]
                           ? info[MRKey(@"kMRMediaRemoteNowPlayingInfoArtist", "kMRMediaRemoteNowPlayingInfoArtist")] : @"";
    NSString *album = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoAlbum", "kMRMediaRemoteNowPlayingInfoAlbum")] isKindOfClass:[NSString class]]
                          ? info[MRKey(@"kMRMediaRemoteNowPlayingInfoAlbum", "kMRMediaRemoteNowPlayingInfoAlbum")] : @"";
    NSString *app = gApp ?: @"";
    NSData *artwork = [info[MRKey(@"kMRMediaRemoteNowPlayingInfoArtworkData", "kMRMediaRemoteNowPlayingInfoArtworkData")] isKindOfClass:[NSData class]]
                          ? info[MRKey(@"kMRMediaRemoteNowPlayingInfoArtworkData", "kMRMediaRemoteNowPlayingInfoArtworkData")] : nil;
    NSString *track = [NSString stringWithFormat:@"%@|%@|%@|%@", app, title, artist, album];
    NSString *artworkPath = MRArtworkFile(artwork, track);

    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"title"] = title;
    out[@"artist"] = artist;
    out[@"album"] = album;
    out[@"playing"] = @(gPlaying);
    out[@"app"] = app;
    out[@"pid"] = @(gPID);
    out[@"elapsed"] = @(MRPosition(info));
    out[@"duration"] = @([info[MRKey(@"kMRMediaRemoteNowPlayingInfoDuration", "kMRMediaRemoteNowPlayingInfoDuration")] doubleValue]);
    out[@"rate"] = @([info[MRKey(@"kMRMediaRemoteNowPlayingInfoPlaybackRate", "kMRMediaRemoteNowPlayingInfoPlaybackRate")] doubleValue]);
    out[@"canNext"] = @(MRTakes(4));
    out[@"canPrevious"] = @(MRTakes(5));
    out[@"canSeek"] = @(MRTakes(24));
    out[@"canToggle"] = @(MRTakes(2) || MRTakes(0) || MRTakes(1));
    out[@"artwork"] = artworkPath ?: [NSNull null];

    NSData *line = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    if (!line) return;
    NSString *text = [[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding];
    if (gLastLine && [text isEqualToString:gLastLine]) return;
    gLastLine = text;
    fwrite(line.bytes, 1, line.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void MRRead(void) {
    MRGetInfoFn getInfo = (MRGetInfoFn)MRSymbol("MRMediaRemoteGetNowPlayingInfo");
    MRGetBoolFn getPlaying = (MRGetBoolFn)MRSymbol("MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    MRGetStringFn getApp = (MRGetStringFn)MRSymbol("MRMediaRemoteGetNowPlayingApplicationDisplayID");
    MRGetIntFn getPID = (MRGetIntFn)MRSymbol("MRMediaRemoteGetNowPlayingApplicationPID");
    MRGetArrayFn getCommands = (MRGetArrayFn)MRSymbol("MRMediaRemoteCopySupportedCommands");
    if (!getInfo) exit(1);

    getInfo(gQueue, ^(NSDictionary *info) {
        gInfo = info ?: @{};
        void (^afterApp)(NSString *) = ^(NSString *app) {
            gApp = app ?: @"";
            void (^afterPID)(int32_t) = ^(int32_t pid) {
                gPID = pid;
                void (^afterCommands)(NSArray *) = ^(NSArray *commands) {
                    gCommands = commands;
                    gHasState = YES;
                    MREmit();
                };
                if (getCommands) getCommands(gQueue, afterCommands); else afterCommands(nil);
            };
            if (getPID) getPID(gQueue, afterPID); else afterPID(0);
        };
        if (getPlaying) {
            getPlaying(gQueue, ^(BOOL playing) {
                gPlaying = playing;
                if (getApp) getApp(gQueue, afterApp); else afterApp(@"");
            });
        } else {
            gPlaying = NO;
            if (getApp) getApp(gQueue, afterApp); else afterApp(@"");
        }
    });
}

/// Entry point for `now-playing.pl LIB watch`.
__attribute__((visibility("default"))) void end4mac_now_playing_watch(void) {
    gQueue = dispatch_queue_create("com.end4mac.nowplaying.helper", DISPATCH_QUEUE_SERIAL);
    MRRegisterFn registerNotifications = (MRRegisterFn)MRSymbol("MRMediaRemoteRegisterForNowPlayingNotifications");
    if (registerNotifications) registerNotifications(gQueue);

    [[NSFileManager defaultManager] removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"end4mac-now-playing"] error:nil];
    NSArray *names = @[
        MRConstant("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
        MRConstant("kMRMediaRemoteNowPlayingApplicationDidChangeNotification"),
        MRConstant("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"),
        MRConstant("kMRMediaRemoteSupportedCommandsDidChangeNotification")
    ];
    for (NSString *name in names) {
        if (!name) continue;
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(gQueue, ^{ MRRead(); });
        }];
    }

    // The position moves on its own while something plays and MediaRemote
    // doesn't announce that, and a command an app ignores sends no
    // notification either; re-read once a second. Identical results are not
    // printed again, so this stays quiet while nothing changes.
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        // End4Mac went away: don't linger as an orphan.
        if (getppid() == 1) exit(0);
        // Only the playback position moves on its own, and only while playing.
        // Paused or idle changes (track, app, play state, commands) are pushed
        // by MediaRemote's notifications above, so idle sessions don't wake
        // MediaRemote once a second for an answer that cannot have changed.
        if (gHasState && gPlaying) MRRead();
    });
    dispatch_resume(timer);

    MRRead();
    dispatch_main();
}

// MARK: - send

static void MRFinish(BOOL ok) {
    // The command travels to the playing app on MediaRemote's queue: give it a
    // moment before perl exits.
    usleep(220000);
    exit(ok ? 0 : 1);
}

/// Entry point for `now-playing.pl LIB send COMMAND [SECONDS]`.
__attribute__((visibility("default"))) void end4mac_now_playing_send(void) {
    NSArray<NSString *> *arguments = [NSProcessInfo processInfo].arguments;
    NSUInteger index = [arguments indexOfObject:@"send"];
    if (index == NSNotFound || index + 1 >= arguments.count) exit(1);
    NSString *command = arguments[index + 1];
    MRSendFn send = (MRSendFn)MRSymbol("MRMediaRemoteSendCommand");
    if (!send) exit(1);

    if ([command isEqualToString:@"togglePlayPause"]) MRFinish(send(2, NULL));
    if ([command isEqualToString:@"play"]) MRFinish(send(0, NULL));
    if ([command isEqualToString:@"pause"]) MRFinish(send(1, NULL));
    if ([command isEqualToString:@"nextTrack"]) MRFinish(send(4, NULL));
    if ([command isEqualToString:@"previousTrack"]) MRFinish(send(5, NULL));
    if ([command isEqualToString:@"seek"]) {
        double seconds = index + 2 < arguments.count ? [arguments[index + 2] doubleValue] : 0;
        NSString *key = MRConstant("kMRMediaRemoteOptionPlaybackPosition");
        NSDictionary *options = key ? @{key: @(MAX(seconds, 0))} : @{};
        MRFinish(send(24, (__bridge CFDictionaryRef)options));
    }
    if ([command isEqualToString:@"skipBackward"] || [command isEqualToString:@"skipForward"]) {
        gQueue = dispatch_queue_create("com.end4mac.nowplaying.send", DISPATCH_QUEUE_SERIAL);
        MRGetInfoFn getInfo = (MRGetInfoFn)MRSymbol("MRMediaRemoteGetNowPlayingInfo");
        if (!getInfo) exit(1);
        getInfo(gQueue, ^(NSDictionary *info) {
            double target = MRPosition(info ?: @{}) + ([command isEqualToString:@"skipForward"] ? 15 : -15);
            NSString *key = MRConstant("kMRMediaRemoteOptionPlaybackPosition");
            NSDictionary *options = key ? @{key: @(MAX(target, 0))} : @{};
            MRFinish(send(24, (__bridge CFDictionaryRef)options));
        });
        dispatch_main();
    }
    exit(1);
}
