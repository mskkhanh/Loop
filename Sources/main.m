#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import "LoopChannel.h"
#import "LoopBackground.h"
#import "LoopCaptureStatus.h"
#import "LoopFocus.h"
#import "LoopFocusOverlay.h"
#import "LoopFocusWindow.h"
#import "LoopGuard.h"
#import "LoopPlayback.h"

static const OSType LoopHotKeySignature = 'Loop';
static const UInt32 LoopPlaybackHotKeyID = 1;
static const UInt32 LoopCaptureHotKeyID = 2;
static const UInt32 LoopFocusHotKeyID = 3;
static const UInt32 LoopFocusStopHotKeyID = 4;
static NSString *const LoopCaptureShortcut = @"Ctrl + Z";

@interface LoopAgent : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) LoopPlayback *playback;
@property (nonatomic, strong) LoopBackground *background;
@property (nonatomic, strong) LoopGuard *guard;
@property (nonatomic, strong) LoopFocus *focus;
@property (nonatomic, strong) LoopFocusOverlay *focusOverlay;
@property (nonatomic, strong, nullable) NSTask *panel;
@property (nonatomic, strong, nullable) NSTask *capture;
@property (nonatomic, strong, nullable) LoopChannel *channel;
@property (nonatomic) BOOL closingPanel;
@property (nonatomic) BOOL capturePending;
@property (nonatomic) BOOL panelIsFocus;
@property (nonatomic) BOOL musicPending;
@property (nonatomic, strong, nullable) NSNumber *pendingFocusTab;
@property (nonatomic) NSUInteger focusPresentation;
- (void)beginCapture;
@end

static OSStatus HandleLoopHotKey(EventHandlerCallRef handler, EventRef event, void *context) {
    EventHotKeyID hotKey;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL,
                          sizeof hotKey, NULL, &hotKey) != noErr ||
        hotKey.signature != LoopHotKeySignature) return eventNotHandledErr;
    LoopAgent *agent = (__bridge LoopAgent *)context;
    if (hotKey.id == LoopPlaybackHotKeyID) [agent.playback togglePlayback];
    else if (hotKey.id == LoopCaptureHotKeyID) [agent beginCapture];
    else if (hotKey.id == LoopFocusHotKeyID) [agent.focus toggle];
    else if (hotKey.id == LoopFocusStopHotKeyID) [agent.focus handleCommand:@{@"command": @"focusStop"}];
    else return eventNotHandledErr;
    return noErr;
}

@implementation LoopAgent {
    EventHandlerRef _hotKeyHandler;
    EventHotKeyRef _playbackHotKey;
    EventHotKeyRef _captureHotKey;
    EventHotKeyRef _focusHotKey;
    EventHotKeyRef _focusStopHotKey;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.playback = [[LoopPlayback alloc] initWithDefaults:NSUserDefaults.standardUserDefaults
                                                   bundle:NSBundle.mainBundle];
    self.background = [LoopBackground new];
    [self.background applyDefaults];
    self.guard = [LoopGuard new];
    [self.guard start];
    self.focus = [LoopFocus new];
    self.focusOverlay = [LoopFocusOverlay new];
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
    self.focus.onChange = ^{ [weakSelf focusChanged]; };
    self.focus.onTick = ^{ [weakSelf showFocusTime]; };
    self.focus.onEventDue = ^(NSDictionary *event) { [weakSelf.focusOverlay showEvent:event]; };
    self.focusOverlay.onOpen = ^{ [weakSelf openFocusWindow]; };
    self.focusOverlay.onHoverOpen = ^BOOL {
        LoopAgent *agent = weakSelf;
        if ((agent.panel.isRunning && (!agent.panelIsFocus || agent.closingPanel)) ||
            agent.capture.isRunning || agent.capturePending || LoopScreenshotInProgress()) return NO;
        return [agent showFocusTab:@(LoopFocusTabTimer)];
    };
    self.focusOverlay.onOpenStats = ^{ [weakSelf showFocusTab:@(LoopFocusTabStatistics)]; };
    self.focusOverlay.onFrameChange = ^(NSRect frame) {
        LoopAgent *agent = weakSelf;
        if (!agent.panelIsFocus || agent.closingPanel) return;
        if (NSIsEmptyRect(frame) && !agent.focusOverlay.focusWindowOpen) [agent closePanel];
        else [agent.channel send:@{@"pillFrame": NSStringFromRect(frame)}];
    };
    [self.focus resume];
    [self registerShortcuts];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-panel"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf.statusItem.button performClick:nil]; });
    }
}

- (void)showFocusTime {
    [self.focusOverlay showTitle:self.focus.statusTitle task:self.focus.task
                        showTask:self.focus.pillTask showClock:self.focus.pillClock];
}

- (void)focusChanged {
    BOOL hadPill = !NSIsEmptyRect(self.focusOverlay.visiblePillFrame);
    [self showFocusTime];
    if (self.panel.isRunning && self.panelIsFocus && !self.closingPanel) {
        [self.channel send:@{@"focus": self.focus.state}];
    } else if (!hadPill) {
        [self prepareFocusPanel];
    }
}

- (void)registerShortcuts {
    EventTypeSpec event = {kEventClassKeyboard, kEventHotKeyReleased};
    EventTargetRef target = GetApplicationEventTarget();
    OSStatus status = InstallEventHandler(target, HandleLoopHotKey, 1, &event,
                                          (__bridge void *)self, &_hotKeyHandler);
    if (status != noErr) {
        NSLog(@"Loop could not install playback shortcut handler (%d)", (int)status);
        return;
    }

    EventHotKeyID hotKey = {LoopHotKeySignature, LoopPlaybackHotKeyID};
    status = RegisterEventHotKey(kVK_ANSI_1, optionKey | cmdKey, hotKey, target,
                                 kEventHotKeyExclusive, &_playbackHotKey);
    if (status != noErr) NSLog(@"Loop could not register ⌥⌘1 (%d)", (int)status);
    EventHotKeyID focusKey = {LoopHotKeySignature, LoopFocusHotKeyID};
    status = RegisterEventHotKey(kVK_ANSI_2, optionKey | cmdKey, focusKey, target,
                                 kEventHotKeyExclusive, &_focusHotKey);
    if (status != noErr) NSLog(@"Loop could not register ⌥⌘2 (%d)", (int)status);
    EventHotKeyID stopKey = {LoopHotKeySignature, LoopFocusStopHotKeyID};
    status = RegisterEventHotKey(kVK_ANSI_2, shiftKey | optionKey | cmdKey, stopKey, target,
                                 kEventHotKeyExclusive, &_focusStopHotKey);
    if (status != noErr) NSLog(@"Loop could not register ⇧⌥⌘2 (%d)", (int)status);
    if (![self registerCaptureShortcut]) {
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
            selector:@selector(applicationExited:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    }
}

- (BOOL)registerCaptureShortcut {
    if (_captureHotKey) return YES;
    if (!_hotKeyHandler) return NO;
    EventHotKeyID hotKey = {LoopHotKeySignature, LoopCaptureHotKeyID};
    if (RegisterEventHotKey(kVK_ANSI_Z, controlKey, hotKey, GetApplicationEventTarget(),
                            kEventHotKeyExclusive, &_captureHotKey) != noErr) return NO;
    if (self.panelIsFocus && !self.closingPanel) [self.channel send:@{@"captureShortcut": LoopCaptureShortcut}];
    return YES;
}

- (void)applicationExited:(NSNotification *)notification {
    if ([self registerCaptureShortcut]) {
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self
            name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    }
}

- (void)beginCapture {
    if (self.capture.isRunning) return;
    // The Pomodoro window stays open so that it can be captured too. The music panel closes first.
    if (self.panel.isRunning && !self.panelIsFocus) {
        self.capturePending = YES;
        [self closePanel];
        return;
    }
    self.capturePending = NO;
    NSURL *url = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/Loop Capture.app"];
    NSURL *executable = [NSBundle bundleWithURL:url].executableURL;
    if (!executable) {
        NSLog(@"Loop could not locate its screenshot helper");
        return;
    }
    NSTask *task = [NSTask new];
    task.executableURL = executable;
    NSError *error = nil;
    if ([task launchAndReturnError:&error]) self.capture = task;
    else NSLog(@"Loop could not start a screenshot: %@", error);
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
        @"captureShortcut": _captureHotKey ? LoopCaptureShortcut : @"",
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
        [self.guard readState:^(NSArray *rules) {
            [channel send:@{@"rules": rules}];
        }];
    } else if ([command isEqual:@"setWidgetBlock"]) {
        NSString *identifier = request[@"id"];
        NSNumber *blocked = request[@"blocked"];
        if (![identifier isKindOfClass:NSString.class] || ![blocked isKindOfClass:NSNumber.class]) return;
        __weak LoopChannel *channel = self.channel;
        [self.background setBlocked:blocked.boolValue forWidget:identifier reply:^(NSArray *widgets, BOOL success) {
            [channel send:@{@"widgets": widgets, @"widgetMessage": success ? @"" : @"macOS chưa áp dụng thay đổi."}];
        }];
    } else if ([command isEqual:@"setGuardRule"]) {
        NSString *identifier = request[@"id"];
        NSNumber *enabled = request[@"enabled"];
        if (![identifier isKindOfClass:NSString.class] || ![enabled isKindOfClass:NSNumber.class]) return;
        __weak LoopChannel *channel = self.channel;
        [self.guard setEnabled:enabled.boolValue forRule:identifier reply:^(NSArray *rules, BOOL success) {
            [channel send:@{@"rules": rules, @"widgetMessage": success ? @"" : @"macOS chưa áp dụng thay đổi."}];
        }];
    } else if ([command isEqual:@"focusShow"]) {
        [self showFocusTab:@(LoopFocusTabTimer)];
    } else if ([command hasPrefix:@"focus"]) {
        [self.focus handleCommand:request];
    } else if ([command isEqual:@"capture"]) {
        [self beginCapture];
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
    if (self.musicPending) {
        self.musicPending = NO;
    } else if (self.panel.isRunning && !self.panelIsFocus) {
        [self closePanel];
    } else if (self.panel.isRunning && self.focusOverlay.focusWindowOpen && !self.closingPanel) {
        [self.channel send:@{@"hide": @YES}];
    } else {
        [self showPanel];
    }
}

- (void)showPanel {
    if (self.capture.isRunning || self.capturePending) return;
    if (!self.panel.isRunning) {
        [self launchPanelForFocus:NO];
    } else if (self.panelIsFocus && !self.focusOverlay.focusWindowOpen) {
        self.musicPending = YES;
        self.pendingFocusTab = nil;
        [self closePanel];
    }
}

- (void)openFocusWindow {
    if (self.capture.isRunning || self.capturePending) return;
    if (self.pendingFocusTab) {
        self.pendingFocusTab = nil;
    } else if (self.panel.isRunning && self.panelIsFocus && !self.closingPanel && self.focusOverlay.focusWindowOpen) {
        [self.channel send:@{@"hide": @YES}];
    } else {
        [self showFocusTab:@(LoopFocusTabTimer)];
    }
}

- (BOOL)showFocusTab:(NSNumber *)tab {
    if (self.capture.isRunning || self.capturePending) return NO;
    if (self.panel.isRunning && (!self.panelIsFocus || self.closingPanel)) {
        // A second click can request statistics while the previous helper is still exiting.
        self.musicPending = NO;
        self.pendingFocusTab = tab;
        [self closePanel];
        return NO;
    }
    if (!self.panel.isRunning && ![self launchPanelForFocus:YES]) return NO;
    NSRect pill = self.focusOverlay.visiblePillFrame;
    // A hide from the previous presentation can still be in the pipe.
    [self.channel send:@{@"show": tab, @"pillFrame": NSStringFromRect(pill),
                         @"pointerWasInside": @(NSPointInRect(NSEvent.mouseLocation, pill)),
                         @"presentation": @(++self.focusPresentation)}];
    self.focusOverlay.focusWindowOpen = YES;
    return YES;
}

- (void)prepareFocusPanel {
    if (!self.panel.isRunning && !NSIsEmptyRect(self.focusOverlay.visiblePillFrame)) [self launchPanelForFocus:YES];
}

- (void)closePanel {
    if (self.closingPanel) return;
    self.closingPanel = YES;
    [self.channel send:@{@"close": @YES}];
}

- (BOOL)launchPanelForFocus:(BOOL)focus {
    [self applicationExited:nil];

    NSRect anchor = focus ? self.focusOverlay.pillFrame : [self panelAnchor];
    NSURL *app = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/Loop Menu.app"];
    NSURL *executable = [NSBundle bundleWithURL:app].executableURL;
    if (!executable) {
        NSLog(@"Loop could not locate its menu helper");
        return NO;
    }

    NSTask *panel = [NSTask new];
    panel.executableURL = executable;
    panel.arguments = focus ? @[NSStringFromRect(anchor), @"--focus"] : @[NSStringFromRect(anchor)];
    NSPipe *commands = [NSPipe pipe];
    NSPipe *updates = [NSPipe pipe];
    panel.standardOutput = commands;
    panel.standardInput = updates;

    LoopChannel *channel = [[LoopChannel alloc] initWithInput:commands.fileHandleForReading
                                                      output:updates.fileHandleForWriting];
    __weak LoopAgent *weakSelf = self;
    [channel receive:^(NSDictionary *request) {
        LoopAgent *agent = weakSelf;
        if ([request[@"ready"] boolValue]) {
            [agent sendState];
        } else if (request[@"hidden"]) {
            if (!agent.closingPanel && [request[@"hidden"] isEqual:@(agent.focusPresentation)]) {
                agent.focusOverlay.focusWindowOpen = NO;
                if (NSIsEmptyRect(agent.focusOverlay.visiblePillFrame)) [agent closePanel];
            }
        } else if (request) {
            [agent receiveCommand:request];
        }
    }];
    panel.terminationHandler = ^(NSTask *finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            LoopAgent *agent = weakSelf;
            if (agent.panel != finished) return;
            if (finished.terminationStatus != 0) {
                NSLog(@"Loop menu exited with status %d", finished.terminationStatus);
            }
            BOOL prepare = !agent.panelIsFocus || agent.closingPanel;
            BOOL music = agent.musicPending;
            NSNumber *tab = agent.pendingFocusTab;
            [agent.channel close];
            agent.channel = nil;
            agent.panel = nil;
            agent.closingPanel = NO;
            agent.panelIsFocus = NO;
            agent.musicPending = NO;
            agent.pendingFocusTab = nil;
            agent.focusOverlay.focusWindowOpen = NO;
            if (agent.capturePending) [agent beginCapture];
            else if (music) [agent showPanel];
            else if (tab) [agent showFocusTab:tab];
            if (prepare) [agent prepareFocusPanel];
        });
    };

    NSError *error = nil;
    if (![panel launchAndReturnError:&error]) {
        NSLog(@"Loop could not launch its menu: %@", error);
        [channel close];
        return NO;
    }
    self.panel = panel;
    [self.channel close];
    self.channel = channel;
    self.closingPanel = NO;
    self.panelIsFocus = focus;
    self.musicPending = NO;
    self.pendingFocusTab = nil;
    self.focusOverlay.focusWindowOpen = NO;
    if (focus) {
        [channel send:@{@"focus": self.focus.state, @"pillFrame": NSStringFromRect(self.focusOverlay.visiblePillFrame)}];
    }
    return YES;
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
    if (_playbackHotKey) UnregisterEventHotKey(_playbackHotKey);
    if (_captureHotKey) UnregisterEventHotKey(_captureHotKey);
    if (_focusHotKey) UnregisterEventHotKey(_focusHotKey);
    if (_focusStopHotKey) UnregisterEventHotKey(_focusStopHotKey);
    if (_hotKeyHandler) RemoveEventHandler(_hotKeyHandler);
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    if (self.capture.isRunning) [self.capture terminate];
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
