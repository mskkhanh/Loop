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
@property (nonatomic, strong) LoopPlayback *playback;
@property (nonatomic, strong) LoopBackground *background;
@property (nonatomic, strong) LoopGuard *guard;
@property (nonatomic, strong) LoopFocus *focus;
@property (nonatomic, strong) LoopFocusOverlay *focusOverlay;
@property (nonatomic, strong, nullable) NSTask *panel;
@property (nonatomic, strong, nullable) NSTask *capture;
@property (nonatomic, strong, nullable) LoopChannel *channel;
@property (nonatomic) BOOL closingPanel;
@property (nonatomic, copy, nullable) NSDictionary *pendingPresentation;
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
    __weak LoopAgent *weakSelf = self;
    self.playback.onChange = ^{ [weakSelf sendState]; };
    self.focus.onChange = ^{ [weakSelf focusChanged]; };
    self.focus.onTick = ^{ [weakSelf showFocusTime]; };
    self.focus.onEventDue = ^(NSDictionary *event) { [weakSelf.focusOverlay showEvent:event]; };
    self.focusOverlay.onOpen = ^{ [weakSelf openFocusWindow]; };
    self.focusOverlay.onHoverOpen = ^BOOL {
        LoopAgent *agent = weakSelf;
        if (agent.closingPanel || LoopScreenshotInProgress()) return NO;
        return [agent showFocusTab:@(LoopFocusTabTimer)];
    };
    self.focusOverlay.onNoteHover = ^{ [weakSelf sendMusicRequest:@{@"musicOpen": @YES}]; };
    self.focusOverlay.onNoteClick = ^{ [weakSelf sendMusicRequest:@{@"musicToggle": @YES}]; };
    self.focusOverlay.onOpenStats = ^{ [weakSelf showFocusTab:@(LoopFocusTabStatistics)]; };
    self.focusOverlay.onFrameChange = ^(NSRect frame) {
        LoopAgent *agent = weakSelf;
        if (!agent.panel.isRunning || agent.closingPanel) return;
        if (NSIsEmptyRect(frame) && !agent.focusOverlay.focusWindowOpen) [agent closePanel];
        else [agent.channel send:@{@"pillFrame": NSStringFromRect(frame)}];
    };
    [self.focus resume];
    [self registerShortcuts];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-panel"]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showFocus:@{@"show": @(LoopFocusTabTimer), @"music": @YES}];
        });
    }
}

- (void)showFocusTime {
    [self.focusOverlay showTitle:self.focus.statusTitle task:self.focus.task
                        showTask:self.focus.pillTask showClock:self.focus.pillClock];
}

- (void)focusChanged {
    BOOL hadPill = !NSIsEmptyRect(self.focusOverlay.visiblePillFrame);
    [self showFocusTime];
    if (self.panel.isRunning && !self.closingPanel) {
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
    if (!self.closingPanel) [self.channel send:@{@"captureShortcut": LoopCaptureShortcut}];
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
    // Keep the Pomodoro window available for capture.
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
    if (self.focusOverlay) [self showFocusTab:@(LoopFocusTabTimer)];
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
            [channel send:@{@"widgets": widgets, @"changed": identifier, @"widgetMessage": success ? @"" : @"macOS chưa áp dụng thay đổi."}];
        }];
    } else if ([command isEqual:@"setGuardRule"]) {
        NSString *identifier = request[@"id"];
        NSNumber *enabled = request[@"enabled"];
        if (![identifier isKindOfClass:NSString.class] || ![enabled isKindOfClass:NSNumber.class]) return;
        __weak LoopChannel *channel = self.channel;
        [self.guard setEnabled:enabled.boolValue forRule:identifier reply:^(NSArray *rules, BOOL success) {
            [channel send:@{@"rules": rules, @"changed": identifier, @"widgetMessage": success ? @"" : @"macOS chưa áp dụng thay đổi."}];
        }];
    } else if ([command hasPrefix:@"focus"]) {
        [self.focus handleCommand:request];
    } else if ([command isEqual:@"capture"]) {
        if (!_captureHotKey) [self beginCapture];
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

- (void)openFocusWindow {
    if (self.capture.isRunning) return;
    if (self.pendingPresentation) {
        self.pendingPresentation = nil;
    } else if (self.panel.isRunning && !self.closingPanel && self.focusOverlay.focusWindowOpen) {
        [self.channel send:@{@"hide": @YES}];
    } else {
        [self showFocusTab:@(LoopFocusTabTimer)];
    }
}

- (void)sendMusicRequest:(NSDictionary *)request {
    if (LoopScreenshotInProgress() || self.capture.isRunning || self.closingPanel) return;
    if (!self.panel.isRunning && ![self launchPanel]) return;
    [self.channel send:request];
}

- (BOOL)showFocusTab:(NSNumber *)tab {
    return [self showFocus:@{@"show": tab}];
}

- (BOOL)showFocus:(NSDictionary *)request {
    if (self.capture.isRunning) return NO;
    if (self.panel.isRunning && self.closingPanel) {
        // A second click can request statistics while the previous helper is still exiting.
        self.pendingPresentation = request;
        return NO;
    }
    if (!self.panel.isRunning && ![self launchPanel]) return NO;
    NSRect pill = self.focusOverlay.visiblePillFrame;
    // A hide from the previous presentation can still be in the pipe.
    NSMutableDictionary *presentation = [request mutableCopy];
    presentation[@"pillFrame"] = NSStringFromRect(pill);
    presentation[@"anchor"] = NSStringFromRect(self.focusOverlay.windowAnchor);
    presentation[@"pointerWasInside"] = @(NSPointInRect(NSEvent.mouseLocation, pill));
    presentation[@"presentation"] = @(++self.focusPresentation);
    [self.channel send:presentation];
    self.focusOverlay.focusWindowOpen = YES;
    return YES;
}

- (void)prepareFocusPanel {
    if (!self.panel.isRunning && !NSIsEmptyRect(self.focusOverlay.visiblePillFrame)) [self launchPanel];
}

- (void)closePanel {
    if (self.closingPanel) return;
    self.closingPanel = YES;
    [self.channel send:@{@"close": @YES}];
}

- (BOOL)launchPanel {
    [self applicationExited:nil];

    NSURL *app = [NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/Loop Menu.app"];
    NSURL *executable = [NSBundle bundleWithURL:app].executableURL;
    if (!executable) {
        NSLog(@"Loop could not locate its menu helper");
        return NO;
    }

    NSTask *panel = [NSTask new];
    panel.executableURL = executable;
    panel.arguments = @[NSStringFromRect(self.focusOverlay.windowAnchor)];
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
        } else if (request[@"musicShown"]) {
            agent.focusOverlay.musicPinned = [request[@"musicPinned"] boolValue];
            agent.focusOverlay.musicOpen = [request[@"musicShown"] boolValue];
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
            BOOL prepare = agent.closingPanel;
            NSDictionary *presentation = agent.pendingPresentation;
            [agent.channel close];
            agent.channel = nil;
            agent.panel = nil;
            agent.closingPanel = NO;
            agent.pendingPresentation = nil;
            agent.focusOverlay.focusWindowOpen = NO;
            agent.focusOverlay.musicOpen = NO;
            if (presentation) [agent showFocus:presentation];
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
    self.pendingPresentation = nil;
    self.focusOverlay.focusWindowOpen = NO;
    self.focusOverlay.musicOpen = NO;
    [channel send:@{@"focus": self.focus.state, @"pillFrame": NSStringFromRect(self.focusOverlay.visiblePillFrame)}];
    return YES;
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
