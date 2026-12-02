#import <AppKit/AppKit.h>
#import "LoopChannel.h"
#import "LoopPlayback.h"

int RunLoopPanel(NSRect anchor);

@interface LoopAgent : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) LoopPlayback *playback;
@property (nonatomic, strong, nullable) NSTask *panel;
@property (nonatomic, strong, nullable) LoopChannel *channel;
@property (nonatomic) BOOL closingPanel;
@end

@implementation LoopAgent

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.playback = [[LoopPlayback alloc] initWithDefaults:NSUserDefaults.standardUserDefaults
                                                   bundle:NSBundle.mainBundle];
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"music.note" accessibilityDescription:nil];
    symbol.template = YES;
    button.image = symbol;
    button.accessibilityLabel = @"Loop";
    button.toolTip = @"Loop";
    button.target = self;
    button.action = @selector(togglePanel:);

    __weak LoopAgent *weakSelf = self;
    self.playback.onChange = ^{ [weakSelf sendState]; };
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-panel"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf showPanel]; });
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application hasVisibleWindows:(BOOL)visible {
    [self showPanel];
    return YES;
}

- (void)sendState {
    if (!self.channel || self.closingPanel) return;

    NSMutableArray *tracks = [NSMutableArray array];
    for (LoopTrack *track in self.playback.tracks) {
        [tracks addObject:@{@"id": track.identifier, @"title": track.title}];
    }
    [self.channel send:@{
        @"tracks": tracks,
        @"playing": @(self.playback.isPlaying),
        @"current": self.playback.currentTrack.identifier ?: @"",
        @"mode": @(self.playback.repeatMode),
        @"message": self.playback.message ?: @"",
    }];
}

- (void)receiveCommand:(NSDictionary *)request {
    NSString *command = request[@"command"];
    if ([command isEqual:@"toggle"]) {
        [self.playback togglePlayback];
    } else if ([command isEqual:@"mode"]) {
        NSInteger mode = [request[@"mode"] integerValue];
        if (mode >= LoopRepeatOff && mode <= LoopRepeatTrack) self.playback.repeatMode = (LoopRepeatMode)mode;
    } else if ([command isEqual:@"add"]) {
        NSString *file = request[@"path"];
        if ([file isKindOfClass:NSString.class] && file.length) {
            [self.playback addAudioAtURL:[NSURL fileURLWithPath:file]];
        }
    } else if ([command isEqual:@"restore"]) {
        [self.playback restoreSounds];
    } else if ([command isEqual:@"quit"]) {
        [NSApp terminate:nil];
    } else if ([command isEqual:@"play"] || [command isEqual:@"remove"]) {
        for (LoopTrack *track in self.playback.tracks) {
            if (![track.identifier isEqual:request[@"id"]]) continue;
            if ([command isEqual:@"play"]) [self.playback activateTrack:track];
            else [self.playback removeTrack:track];
            break;
        }
    }
}

- (void)togglePanel:(NSStatusBarButton *)sender {
    if (self.panel.isRunning) {
        self.closingPanel = YES;
        [self.channel send:@{@"close": @YES}];
    } else {
        [self showPanel];
    }
}

- (void)showPanel {
    if (self.panel.isRunning) return;

    NSStatusBarButton *button = self.statusItem.button;
    NSRect anchor = [button.window convertRectToScreen:[button convertRect:button.bounds toView:nil]];
    if (NSIsEmptyRect(anchor)) {
        NSRect screen = NSScreen.mainScreen.visibleFrame;
        anchor = NSMakeRect(NSMaxX(screen) - 260, NSMaxY(screen), 24, 24);
    }

    // Keep window and file-picker frameworks out of the resident process.
    NSTask *panel = [NSTask new];
    panel.executableURL = NSBundle.mainBundle.executableURL;
    panel.arguments = @[@"--panel", NSStringFromRect(anchor)];
    NSPipe *commands = [NSPipe pipe];
    NSPipe *updates = [NSPipe pipe];
    panel.standardOutput = commands;
    panel.standardInput = updates;

    LoopChannel *channel = [[LoopChannel alloc] initWithInput:commands.fileHandleForReading
                                                      output:updates.fileHandleForWriting];
    __weak LoopAgent *weakSelf = self;
    [channel receive:^(NSDictionary *request) {
        if (request) [weakSelf receiveCommand:request];
    }];
    panel.terminationHandler = ^(NSTask *finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            LoopAgent *agent = weakSelf;
            if (agent.panel != finished) return;
            [agent.channel close];
            agent.channel = nil;
            agent.panel = nil;
            agent.closingPanel = NO;
        });
    };

    if (![panel launchAndReturnError:NULL]) {
        [channel close];
        return;
    }
    self.panel = panel;
    self.channel = channel;
    self.closingPanel = NO;
    [self sendState];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self.channel send:@{@"close": @YES}];
    [self.channel close];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 3 && strcmp(argv[1], "--panel") == 0) {
            return RunLoopPanel(NSRectFromString(@(argv[2])));
        }

        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        LoopAgent *delegate = [LoopAgent new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
