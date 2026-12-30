// Runs inside /usr/bin/perl, which macOS lets talk to MediaRemote. Streams the
// now-playing state as JSON lines on stdout and takes commands on stdin.
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*GetInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*GetClient)(dispatch_queue_t, void (^)(id));
typedef void (*GetPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*Register)(dispatch_queue_t);
typedef Boolean (*Send)(int, CFDictionaryRef);
typedef void (*Seek)(double);
typedef CFStringRef (*ClientString)(id);

static GetInfo getInfo; static GetClient getClient; static GetPlaying getPlaying;
static Send sendCommand; static Seek seekTo; static ClientString clientBundle, clientParent;
static NSString *lastLine, *lastArt;
static dispatch_queue_t q;

static void emit(void) {
    getClient(q, ^(id client) {
        NSString *bundle = @"";
        if (client) {
            NSString *parent = clientParent ? (__bridge NSString *)clientParent(client) : nil;
            NSString *own = clientBundle ? (__bridge NSString *)clientBundle(client) : nil;
            bundle = parent.length ? parent : (own ?: @"");
        }
        getPlaying(q, ^(Boolean playing) {
            getInfo(q, ^(CFDictionaryRef raw) {
                NSDictionary *i = (__bridge NSDictionary *)raw;
                NSString *(^key)(NSString *) = ^(NSString *k) { return [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k]; };
                NSMutableDictionary *o = [NSMutableDictionary dictionary];
                NSString *title = i[key(@"Title")];
                o[@"title"] = title ?: @"";
                o[@"artist"] = i[key(@"Artist")] ?: @"";
                o[@"album"] = i[key(@"Album")] ?: @"";
                o[@"duration"] = i[key(@"Duration")] ?: @0;
                o[@"elapsed"] = i[key(@"ElapsedTime")] ?: @0;
                NSDate *ts = i[key(@"Timestamp")];
                o[@"timestamp"] = @(ts ? ts.timeIntervalSince1970 : 0);
                o[@"rate"] = i[key(@"PlaybackRate")] ?: @(playing ? 1 : 0);
                o[@"playing"] = @(playing ? YES : NO);
                o[@"bundle"] = bundle;
                for (NSString *k in o.allKeys)
                    if ([o[k] isKindOfClass:NSNumber.class] && !isfinite([o[k] doubleValue])) o[k] = @0;
                NSData *art = i[key(@"ArtworkData")];
                NSString *artID = art ? [NSString stringWithFormat:@"%lu-%lu", (unsigned long)art.length, (unsigned long)art.hash] : @"";
                o[@"artID"] = artID;
                NSData *d = [NSJSONSerialization dataWithJSONObject:o options:NSJSONWritingSortedKeys error:nil];
                if (!d) return;
                NSString *line = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
                if ([line isEqualToString:lastLine]) return;
                lastLine = line;
                // Artwork is sent only when it changes; it can be megabytes.
                if (art && ![artID isEqualToString:lastArt]) {
                    o[@"art"] = [art base64EncodedStringWithOptions:0];
                    d = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
                }
                lastArt = artID;
                fwrite(d.bytes, 1, d.length, stdout); fputc('\n', stdout); fflush(stdout);
            });
        });
    });
}

__attribute__((visibility("default"))) void centik_run(void *a, void *b) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        getInfo = dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
        getClient = dlsym(h, "MRMediaRemoteGetNowPlayingClient");
        getPlaying = dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        sendCommand = dlsym(h, "MRMediaRemoteSendCommand");
        seekTo = dlsym(h, "MRMediaRemoteSetElapsedTime");
        clientBundle = dlsym(h, "MRNowPlayingClientGetBundleIdentifier");
        clientParent = dlsym(h, "MRNowPlayingClientGetParentAppBundleIdentifier");
        Register reg = dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (!getInfo || !getClient || !getPlaying || !sendCommand || !reg) { fprintf(stderr, "MediaRemote unavailable\n"); exit(2); }
        q = dispatch_queue_create("centik.nowplaying", DISPATCH_QUEUE_SERIAL);
        reg(q);
        for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"])
            [NSNotificationCenter.defaultCenter addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *x) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), q, ^{ emit(); });
            }];
        // Safety net for players that skip a notification.
        dispatch_source_t t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
        dispatch_source_set_timer(t, DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC, 5 * NSEC_PER_SEC);
        dispatch_source_set_event_handler(t, ^{ emit(); });
        dispatch_resume(t);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            char buf[128];
            while (fgets(buf, sizeof buf, stdin)) {
                if (!strncmp(buf, "seek ", 5)) { if (seekTo) seekTo(atof(buf + 5)); }
                else if (!strncmp(buf, "cmd ", 4)) sendCommand(atoi(buf + 4), NULL);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), q, ^{ emit(); });
            }
            exit(0); // the app has gone away
        });
        CFRunLoopRun();
        dispatch_main();
    }
}
