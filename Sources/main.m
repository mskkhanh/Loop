#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import "LoopChannel.h"
#import "LoopBackground.h"
#import "LoopPlayback.h"

static const OSType LoopHotKeySignature = 'Loop';

typedef NS_ENUM(UInt32, LoopHotKeyAction) {
    LoopHotKeyPlay = 1,
    LoopHotKeyStop,
};

static OSStatus HandleLoopHotKey(EventHandlerCallRef handler, EventRef event, void *context) {
    EventHotKeyID hotKey;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL,
                          sizeof hotKey, NULL, &hotKey) != noErr ||
        hotKey.signature != LoopHotKeySignature) return eventNotHandledErr;

    LoopPlayback *playback = (__bridge LoopPlayback *)context;
    switch (hotKey.id) {
        case LoopHotKeyPlay: [playback playPlayback]; return noErr;
        case LoopHotKeyStop: [playback stopPlayback]; return noErr;
        default: return eventNotHandledErr;
    }
}

@interface LoopAgent : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) LoopPlayback *playback;
@property (nonatomic, strong) LoopBackground *background;
@property (nonatomic, strong, nullable) NSTask *panel;
@property (nonatomic, strong, nullable) LoopChannel *channel;
@property (nonatomic) BOOL closingPanel;
@end

@implementation LoopAgent {
    EventHandlerRef _hotKeyHandler;
    EventHotKeyRef _playHotKey;
    EventHotKeyRef _stopHotKey;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.playback = [[LoopPlayback alloc] initWithDefaults:NSUserDefaults.standardUserDefaults
                                                   bundle:NSBundle.mainBundle];
    self.background = [LoopBackground new];
    [self.background applyDefaults];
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
    [self registerPlaybackShortcuts];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-panel"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf.statusItem.button performClick:nil]; });
    }
}

- (void)registerPlaybackShortcuts {
    EventTypeSpec event = {kEventClassKeyboard, kEventHotKeyPressed};
    EventTargetRef target = GetApplicationEventTarget();
    OSStatus status = InstallEventHandler(target, HandleLoopHotKey, 1, &event,
                                          (__bridge void *)self.playback, &_hotKeyHandler);
    if (status != noErr) {
        NSLog(@"Loop could not install playback shortcut handler (%d)", (int)status);
        return;
    }

    const UInt32 modifiers = cmdKey | shiftKey;
    status = RegisterEventHotKey(kVK_ANSI_1, modifiers, (EventHotKeyID){LoopHotKeySignature, LoopHotKeyPlay},
                                 target, kEventHotKeyExclusive, &_playHotKey);
    if (status != noErr) NSLog(@"Loop could not register ⌘⇧1 (%d)", (int)status);
    status = RegisterEventHotKey(kVK_ANSI_2, modifiers, (EventHotKeyID){LoopHotKeySignature, LoopHotKeyStop},
                                 target, kEventHotKeyExclusive, &_stopHotKey);
    if (status != noErr) NSLog(@"Loop could not register ⌘⇧2 (%d)", (int)status);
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

- (nullable LoopTrack *)trackWithIdentifier:(NSString *)identifier {
    for (LoopTrack *track in self.playback.tracks) {
        if ([track.identifier isEqual:identifier]) return track;
    }
    return nil;
}

- (void)receiveCommand:(NSDictionary *)request {
    NSString *command = request[@"command"];
    if ([command isEqual:@"backgroundSettings"]) {
        __weak LoopChannel *channel = self.channel;
        [self.background readState:^(NSArray *widgets) {
            [channel send:@{@"widgets": widgets}];
        }];
    } else if ([command isEqual:@"setWidgetBlock"]) {
        NSString *identifier = request[@"id"];
        NSNumber *blocked = request[@"blocked"];
        if (![identifier isKindOfClass:NSString.class] || ![blocked isKindOfClass:NSNumber.class]) return;
        __weak LoopChannel *channel = self.channel;
        [self.background setBlocked:blocked.boolValue forWidget:identifier reply:^(NSArray *widgets, BOOL success) {
            [channel send:@{@"widgets": widgets, @"widgetMessage": success ? @"" : @"macOS chưa áp dụng thay đổi."}];
        }];
    } else if ([command isEqual:@"toggle"]) {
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
    } else if ([command isEqual:@"play"] || [command isEqual:@"remove"] || [command isEqual:@"move"]) {
        LoopTrack *track = [self trackWithIdentifier:request[@"id"]];
        if (!track) return;

        if ([command isEqual:@"play"]) {
            [self.playback activateTrack:track];
        } else if ([command isEqual:@"remove"]) {
            [self.playback removeTrack:track];
        } else {
            NSString *before = request[@"before"];
            LoopTrack *destination = before ? [self trackWithIdentifier:before] : nil;
            if (!before || destination) [self.playback moveTrack:track beforeTrack:destination];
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

    NSRect anchor = [self panelAnchor];
    NSURL *app = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/Loop Menu.app"];
    NSURL *executable = [NSBundle bundleWithURL:app].executableURL;
    if (!executable) {
        NSLog(@"Loop could not locate its menu helper");
        return;
    }

    NSTask *panel = [NSTask new];
    panel.executableURL = executable;
    panel.arguments = @[NSStringFromRect(anchor)];
    NSPipe *commands = [NSPipe pipe];
    NSPipe *updates = [NSPipe pipe];
    panel.standardOutput = commands;
    panel.standardInput = updates;

    LoopChannel *channel = [[LoopChannel alloc] initWithInput:commands.fileHandleForReading
                                                      output:updates.fileHandleForWriting];
    __weak LoopAgent *weakSelf = self;
    [channel receive:^(NSDictionary *request) {
        if ([request[@"ready"] boolValue]) [weakSelf sendState];
        else if (request) [weakSelf receiveCommand:request];
    }];
    panel.terminationHandler = ^(NSTask *finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            LoopAgent *agent = weakSelf;
            if (agent.panel != finished) return;
            if (finished.terminationStatus != 0) {
                NSLog(@"Loop menu exited with status %d", finished.terminationStatus);
            }
            [agent.channel close];
            agent.channel = nil;
            agent.panel = nil;
            agent.closingPanel = NO;
        });
    };

    NSError *error = nil;
    if (![panel launchAndReturnError:&error]) {
        NSLog(@"Loop could not launch its menu: %@", error);
        [channel close];
        return;
    }
    self.panel = panel;
    self.channel = channel;
    self.closingPanel = NO;
}

- (NSRect)panelAnchor {
    NSStatusBarButton *button = self.statusItem.button;
    NSRect item = [button.window convertRectToScreen:[button convertRect:button.bounds toView:nil]];
    NSPoint mouse = NSEvent.mouseLocation;
    CGFloat height = NSStatusBar.systemStatusBar.thickness;
    // macOS may report an off-screen window for the button when the menu bar auto-hides.
    for (NSScreen *screen in NSScreen.screens) {
        NSRect bar = NSMakeRect(NSMinX(screen.frame), NSMaxY(screen.frame) - height - 12,
                               NSWidth(screen.frame), height + 12);
        if (NSPointInRect(mouse, bar)) {
            CGFloat width = MAX(NSWidth(item), 24);
            return NSMakeRect(mouse.x - width / 2, NSMaxY(screen.frame) - height, width, height);
        }
        if (!NSIsEmptyRect(item) && NSIntersectsRect(item, bar)) return item;
    }
    NSRect screen = NSScreen.mainScreen.frame;
    return NSMakeRect(NSMaxX(screen) - 260, NSMaxY(screen) - height, 24, height);
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    if (_playHotKey) UnregisterEventHotKey(_playHotKey);
    if (_stopHotKey) UnregisterEventHotKey(_stopHotKey);
    if (_hotKeyHandler) RemoveEventHandler(_hotKeyHandler);
    [self.channel send:@{@"close": @YES}];
    [self.channel close];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) LoopAgent *delegate = [LoopAgent new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
