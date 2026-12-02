#import "LoopPlayback.h"
#import "LoopAudio.h"

static NSString *const PlaylistKey = @"Playlist";
static NSString *const RepeatModeKey = @"RepeatMode";

static NSArray<NSDictionary *> *StandardSounds(void) {
    return @[
        @{@"preset": @"dark-noise",   @"title": @"Dark Noise"},
        @{@"preset": @"bright-noise", @"title": @"Bright Noise"},
        @{@"preset": @"night",        @"title": @"Night"},
        @{@"preset": @"ocean",        @"title": @"Ocean"},
        @{@"preset": @"rain",         @"title": @"Rain"},
    ];
}

@interface LoopTrack ()
@property (nonatomic, copy) NSDictionary *record;
@end

@implementation LoopTrack

- (instancetype)init {
    self = [super init];
    if (self) _identifier = NSUUID.UUID.UUIDString;
    return self;
}

- (NSString *)title { return self.record[@"title"]; }
@end

@interface LoopPlayback ()
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) NSBundle *bundle;
@property (nonatomic, strong) NSMutableArray<LoopTrack *> *playlist;
@property (nonatomic, strong, nullable) LoopTrack *currentTrack;
@property (nonatomic, strong, nullable) LoopTrack *stoppedTrack;
@property (nonatomic, strong, nullable) LoopAudio *player;
@property (nonatomic, copy, nullable) NSString *message;
@end

@implementation LoopPlayback

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults bundle:(NSBundle *)bundle {
    self = [super init];
    if (!self) return nil;

    _defaults = defaults;
    _bundle = bundle;
    _playlist = [NSMutableArray array];
    [defaults registerDefaults:@{RepeatModeKey: @(LoopRepeatList)}];
    NSInteger mode = [defaults integerForKey:RepeatModeKey];
    _repeatMode = mode >= LoopRepeatOff && mode <= LoopRepeatTrack ? mode : LoopRepeatList;

    for (id entry in [defaults arrayForKey:PlaylistKey] ?: StandardSounds()) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *record = entry;
        if (![record[@"title"] isKindOfClass:NSString.class]) continue;
        id preset = record[@"preset"];
        id path = record[@"path"];
        if (![preset isKindOfClass:NSString.class] && ![path isKindOfClass:NSString.class]) continue;
        LoopTrack *track = [LoopTrack new];
        track.record = record;
        [_playlist addObject:track];
    }
    return self;
}

- (NSArray<LoopTrack *> *)tracks { return [self.playlist copy]; }
- (BOOL)isPlaying { return self.player.isPlaying; }

- (void)notify {
    if (self.onChange) self.onChange();
}

- (void)savePlaylist {
    [self.defaults setObject:[self.playlist valueForKey:@"record"] forKey:PlaylistKey];
}

- (NSURL *)urlForTrack:(LoopTrack *)track {
    NSString *preset = track.record[@"preset"];
    if (preset) {
        return [self.bundle URLForResource:preset withExtension:@"wav" subdirectory:@"Sounds"];
    }
    NSData *bookmark = track.record[@"bookmark"];
    if ([bookmark isKindOfClass:NSData.class]) {
        NSURL *resolved = [NSURL URLByResolvingBookmarkData:bookmark
            options:NSURLBookmarkResolutionWithoutUI | NSURLBookmarkResolutionWithoutMounting
            relativeToURL:nil bookmarkDataIsStale:NULL error:NULL];
        if (resolved) return resolved;
    }
    NSString *path = track.record[@"path"];
    return path.length ? [NSURL fileURLWithPath:path] : nil;
}

- (void)addAudioAtURL:(NSURL *)url {
    NSURL *canonical = url.URLByStandardizingPath.URLByResolvingSymlinksInPath;
    for (LoopTrack *track in self.playlist) {
        NSURL *existing = [self urlForTrack:track].URLByStandardizingPath.URLByResolvingSymlinksInPath;
        if ([existing isEqual:canonical]) {
            self.message = @"Bài này đã có trong danh sách.";
            [self notify];
            return;
        }
    }

    LoopAudio *probe = [[LoopAudio alloc] initWithURL:canonical];
    if (!probe) {
        self.message = @"Không đọc được tệp âm thanh này.";
        [self notify];
        return;
    }

    NSString *title = canonical.lastPathComponent.stringByDeletingPathExtension;
    NSMutableDictionary *record = [@{
        @"title": title.length ? title : canonical.lastPathComponent,
        @"path": canonical.path,
    } mutableCopy];
    NSData *bookmark = [canonical bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
        includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
    if (bookmark) record[@"bookmark"] = bookmark;

    LoopTrack *track = [LoopTrack new];
    track.record = record;
    [self.playlist addObject:track];
    self.message = nil;
    [self savePlaylist];
    [self notify];
}

- (void)restoreSounds {
    NSArray *currentPresets = [self.playlist valueForKeyPath:@"record.preset"];
    for (NSDictionary *record in StandardSounds()) {
        if ([currentPresets containsObject:record[@"preset"]]) continue;
        LoopTrack *track = [LoopTrack new];
        track.record = record;
        [self.playlist addObject:track];
    }
    self.message = nil;
    [self savePlaylist];
    [self notify];
}

- (void)clearPlayer {
    self.player.didFinish = nil;
    [self.player stop];
    self.player = nil;
    self.currentTrack = nil;
}

- (void)removeTrack:(LoopTrack *)track {
    if (![self.playlist containsObject:track]) return;
    if (track == self.currentTrack) [self clearPlayer];
    if (track == self.stoppedTrack) self.stoppedTrack = nil;
    [self.playlist removeObjectIdenticalTo:track];
    self.message = nil;
    [self savePlaylist];
    [self notify];
}

- (void)moveTrack:(LoopTrack *)track beforeTrack:(LoopTrack *)destination {
    NSUInteger sourceIndex = [self.playlist indexOfObjectIdenticalTo:track];
    NSUInteger insertIndex = destination ? [self.playlist indexOfObjectIdenticalTo:destination] : self.playlist.count;
    if (sourceIndex == NSNotFound || insertIndex == NSNotFound) return;
    if (sourceIndex == insertIndex || sourceIndex + 1 == insertIndex) return;

    [self.playlist removeObjectAtIndex:sourceIndex];
    if (sourceIndex < insertIndex) insertIndex--;
    [self.playlist insertObject:track atIndex:insertIndex];

    self.message = nil;
    [self savePlaylist];
    [self notify];
}

- (void)setRepeatMode:(LoopRepeatMode)repeatMode {
    _repeatMode = repeatMode;
    self.player.repeats = repeatMode == LoopRepeatTrack;
    [self.defaults setInteger:repeatMode forKey:RepeatModeKey];
    [self notify];
}

- (BOOL)startTrack:(LoopTrack *)track {
    NSURL *url = [self urlForTrack:track];
    if (!url) return NO;
    LoopAudio *candidate = [[LoopAudio alloc] initWithURL:url];
    if (!candidate) return NO;

    candidate.repeats = self.repeatMode == LoopRepeatTrack;
    __weak LoopPlayback *weakSelf = self;
    candidate.didFinish = ^(LoopAudio *player, BOOL success) {
        [weakSelf finishedPlayer:player playingSuccessfully:success];
    };
    BOOL wasPlaying = self.isPlaying;
    [self.player pause];
    if (![candidate play]) {
        if (wasPlaying) [self.player play];
        return NO;
    }

    [self clearPlayer];
    self.player = candidate;
    self.currentTrack = track;
    self.stoppedTrack = nil;
    return YES;
}

- (void)activateTrack:(LoopTrack *)track {
    if (track == self.currentTrack) {
        [self togglePlayback];
        return;
    }
    self.message = [self startTrack:track] ? nil : @"Không phát được bài này. Hãy kiểm tra tệp gốc.";
    [self notify];
}

- (void)playPlayback {
    if (self.isPlaying) return;
    self.message = nil;
    if (self.player) {
        if (![self.player play]) self.message = @"Không thể tiếp tục phát bài này.";
    } else if (self.stoppedTrack || self.playlist.count) {
        [self activateTrack:self.stoppedTrack ?: self.playlist.firstObject];
        return;
    }
    [self notify];
}

- (void)stopPlayback {
    if (!self.player) return;
    self.stoppedTrack = self.currentTrack;
    [self clearPlayer];
    self.message = nil;
    [self notify];
}

- (void)togglePlayback {
    if (!self.isPlaying) {
        [self playPlayback];
        return;
    }
    self.message = nil;
    [self.player pause];
    [self notify];
}

- (void)finishedPlayer:(LoopAudio *)player playingSuccessfully:(BOOL)success {
    if (player != self.player) return;
    NSUInteger finished = [self.playlist indexOfObjectIdenticalTo:self.currentTrack];
    [self clearPlayer];
    self.message = success ? nil : @"Bài vừa phát gặp lỗi.";

    if (finished != NSNotFound && self.repeatMode != LoopRepeatTrack) {
        NSUInteger count = self.playlist.count;
        NSUInteger attempts = self.repeatMode == LoopRepeatList ? count : count - finished - 1;
        for (NSUInteger offset = 1; offset <= attempts; offset++) {
            if ([self startTrack:self.playlist[(finished + offset) % count]]) break;
            self.message = @"Đã bỏ qua bài không mở được.";
        }
    }
    [self notify];
}

@end
