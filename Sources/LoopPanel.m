#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LoopCaptureStatus.h"
#import "LoopChannel.h"
#import "LoopFocusFormat.h"
#import "LoopFocusWindow.h"

static const CGFloat PanelWidth = 318, MusicGap = 4;
static const NSTimeInterval MusicHoverDelay = 0.08, MusicLeaveDelay = 0.15;
static const CGFloat RowHeight = 32, PanelPadding = 4, MessageHeight = 28;
static NSPasteboardType const TrackDragType = @"com.mskkhanh.Loop.playlist-track";

static NSImage *Icon(NSString *name, CGFloat size) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *configuration =
        [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    return [image imageWithSymbolConfiguration:configuration];
}

static NSButton *IconButton(NSString *symbol, NSString *label, id target, SEL action) {
    NSButton *button = [NSButton buttonWithImage:Icon(symbol, 13) target:target action:action];
    button.bezelStyle = NSBezelStyleAccessoryBarAction;
    button.controlSize = NSControlSizeSmall;
    button.contentTintColor = NSColor.labelColor;
    button.toolTip = label;
    button.accessibilityLabel = label;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintEqualToConstant:28].active = YES;
    [button.heightAnchor constraintEqualToConstant:28].active = YES;
    return button;
}

@interface TrackTable : NSTableView
@property (nonatomic, copy) void (^removeSelection)(NSInteger);
@property (nonatomic, copy) void (^activateSelection)(NSInteger);
@end

@implementation TrackTable
- (void)keyDown:(NSEvent *)event {
    if (self.selectedRow >= 0 && (event.keyCode == 51 || event.keyCode == 117)) {
        if (self.removeSelection) self.removeSelection(self.selectedRow);
        return;
    }
    if (self.selectedRow >= 0 && (event.keyCode == 36 || event.keyCode == 49 || event.keyCode == 76)) {
        self.activateSelection(self.selectedRow);
        return;
    }
    [super keyDown:event];
}
@end

@interface TrackRow : NSTableRowView
@end

@implementation TrackRow
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    NSRect highlight = NSInsetRect(self.bounds, 6, 1);
    [[NSColor colorWithWhite:0.12 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:highlight xRadius:6 yRadius:6] fill];
}
@end

@interface TrackCell : NSTableCellView
@property (nonatomic, strong) NSImageView *indicator;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, copy) NSString *trackID;
@property (nonatomic, strong) NSTrackingArea *hoverArea;
- (void)updateRemoveVisibility;
@end

@implementation TrackCell
- (instancetype)initWithTarget:(id)target removeAction:(SEL)action {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    _indicator = [NSImageView new];
    _indicator.imageScaling = NSImageScaleProportionallyDown;
    _indicator.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_indicator];

    NSTextField *title = [NSTextField labelWithString:@""];
    title.font = [NSFont systemFontOfSize:13];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                   forOrientation:NSLayoutConstraintOrientationHorizontal];
    self.textField = title;
    [self addSubview:title];

    _removeButton = IconButton(@"xmark", @"Xóa bài khỏi danh sách", target, action);
    _removeButton.hidden = YES;
    [self addSubview:_removeButton];

    [NSLayoutConstraint activateConstraints:@[
        [_indicator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [_indicator.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_indicator.widthAnchor constraintEqualToConstant:15],
        [_indicator.heightAnchor constraintEqualToConstant:15],
        [title.leadingAnchor constraintEqualToAnchor:_indicator.trailingAnchor constant:9],
        [title.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:_removeButton.leadingAnchor constant:-8],
        [_removeButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-9],
        [_removeButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    return self;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveAlways
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
    [self updateRemoveVisibility];
}

- (void)updateRemoveVisibility {
    NSPoint pointer = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    self.removeButton.hidden = !self.window || !NSPointInRect(pointer, self.visibleRect);
}

- (void)mouseEntered:(NSEvent *)event { self.removeButton.hidden = NO; }
- (void)mouseExited:(NSEvent *)event { self.removeButton.hidden = YES; }

@end

@interface LoopSurface : NSView
@end

@implementation LoopSurface

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    const CGFloat radius = 12;
    const CGFloat pixel = 1.0 / MAX(1.0, self.window.backingScaleFactor);
    NSRect inner = NSInsetRect(self.bounds, pixel, pixel);

    [[NSColor colorWithSRGBRed:0.22 green:0.22 blue:0.22 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill];
    [NSColor.blackColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:inner xRadius:radius - pixel yRadius:radius - pixel] fill];
}

@end

@interface LoopPanel : NSViewController <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, copy) NSDictionary *state;
@property (nonatomic, copy) void (^send)(NSDictionary *);
@property (nonatomic, copy) void (^resize)(CGFloat);
@property (nonatomic, copy) void (^showPicker)(void);
@property (nonatomic, strong) TrackTable *table;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) NSTextField *messageLabel;
@property (nonatomic, strong) NSLayoutConstraint *messageHeight;
@property (nonatomic, copy) NSArray<NSDictionary *> *tracks;
@property (nonatomic, readonly) BOOL draggingTrack;
- (void)refresh;
@end

@implementation LoopPanel

- (void)loadView {
    self.view = [[LoopSurface alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, 220)];
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.view.wantsLayer = YES;
    NSButton *addRow = [NSButton buttonWithTitle:@"Thêm nhạc" image:Icon(@"plus", 10)
        target:self action:@selector(addTrack)];
    addRow.imagePosition = NSImageLeft;
    addRow.bordered = NO;
    addRow.contentTintColor = NSColor.secondaryLabelColor;
    addRow.attributedTitle = [[NSAttributedString alloc] initWithString:addRow.title
        attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:13],
                     NSForegroundColorAttributeName: NSColor.secondaryLabelColor}];
    addRow.alignment = NSTextAlignmentLeft;
    addRow.translatesAutoresizingMaskIntoConstraints = NO;

    self.table = [[TrackTable alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, RowHeight)];
    self.table.headerView = nil;
    self.table.backgroundColor = NSColor.clearColor;
    self.table.rowHeight = RowHeight;
    self.table.intercellSpacing = NSZeroSize;
    self.table.allowsEmptySelection = YES;
    self.table.style = NSTableViewStylePlain;
    self.table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.target = self;
    self.table.action = self.table.doubleAction = @selector(activateTableRow:);
    self.table.accessibilityLabel = @"Danh sách phát";
    [self.table registerForDraggedTypes:@[TrackDragType]];
    [self.table setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    [self.table setDraggingSourceOperationMask:NSDragOperationNone forLocal:NO];
    __weak LoopPanel *weakSelf = self;
    self.table.removeSelection = ^(NSInteger row) {
        LoopPanel *controller = weakSelf;
        if (row < 0 || row >= (NSInteger)controller.tracks.count) return;
        [controller sendCommand:@{@"command": @"remove", @"id": controller.tracks[row][@"id"]}];
    };

    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"Tracks"];
    column.width = PanelWidth;
    column.minWidth = 140;
    [self.table addTableColumn:column];

    self.table.activateSelection = ^(NSInteger row) { [weakSelf activateRow:row]; };
    self.table.nextKeyView = addRow;
    addRow.nextKeyView = self.table;

    self.scroll = [NSScrollView new];
    self.scroll.drawsBackground = NO;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.autohidesScrollers = YES;
    self.scroll.documentView = self.table;
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;

    self.messageLabel = [NSTextField wrappingLabelWithString:@""];
    self.messageLabel.maximumNumberOfLines = 2;
    self.messageLabel.textColor = NSColor.secondaryLabelColor;
    self.messageLabel.font = [NSFont systemFontOfSize:11];
    self.messageLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.messageHeight = [self.messageLabel.heightAnchor constraintEqualToConstant:0];

    for (NSView *view in @[self.scroll, self.messageLabel, addRow]) [self.view addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:PanelPadding],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.messageLabel.topAnchor],
        [self.messageLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [self.messageLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [self.messageLabel.bottomAnchor constraintEqualToAnchor:addRow.topAnchor],
        self.messageHeight,
        [addRow.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [addRow.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],
        [addRow.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-PanelPadding],
        [addRow.heightAnchor constraintEqualToConstant:RowHeight],
    ]];
    [self refresh];
}

- (void)refresh {
    if (!self.isViewLoaded || self.draggingTrack) return;
    NSUInteger previousCount = self.tracks.count;
    self.tracks = self.state[@"tracks"] ?: @[];
    [self.table reloadData];
    self.scroll.hidden = self.tracks.count == 0;

    NSString *message = self.state[@"message"];
    if (!message.length) message = nil;
    self.messageLabel.stringValue = message ?: @"";
    self.messageLabel.hidden = message == nil;
    self.messageHeight.constant = message ? MessageHeight : 0;
    if (self.resize) self.resize((self.tracks.count + 1) * RowHeight + self.messageHeight.constant + 2 * PanelPadding);
    if (previousCount > 0 && self.tracks.count > previousCount) {
        [self.view layoutSubtreeIfNeeded];
        [self.table scrollRowToVisible:(NSInteger)self.tracks.count - 1];
    }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return self.tracks.count;
}

- (id<NSPasteboardWriting>)tableView:(NSTableView *)tableView pasteboardWriterForRow:(NSInteger)row {
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setString:self.tracks[row][@"id"] forType:TrackDragType];
    return item;
}

- (void)tableView:(NSTableView *)tableView draggingSession:(NSDraggingSession *)session
  willBeginAtPoint:(NSPoint)point forRowIndexes:(NSIndexSet *)rows {
    _draggingTrack = YES;
}

- (void)tableView:(NSTableView *)tableView draggingSession:(NSDraggingSession *)session
        endedAtPoint:(NSPoint)point operation:(NSDragOperation)operation {
    _draggingTrack = NO;
    [self refresh];
}

- (NSDragOperation)tableView:(NSTableView *)tableView validateDrop:(id<NSDraggingInfo>)info
                 proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)operation {
    if (info.draggingSource != tableView || ![info.draggingPasteboard stringForType:TrackDragType]) {
        return NSDragOperationNone;
    }
    NSInteger end = (NSInteger)self.tracks.count;
    if (operation == NSTableViewDropOn && row >= 0 && row < end) {
        NSPoint pointer = [tableView convertPoint:info.draggingLocation fromView:nil];
        if (pointer.y >= NSMidY([tableView rectOfRow:row])) row++;
    }
    [tableView setDropRow:MIN(MAX(row, 0), end) dropOperation:NSTableViewDropAbove];
    return NSDragOperationMove;
}

- (BOOL)tableView:(NSTableView *)tableView acceptDrop:(id<NSDraggingInfo>)info
              row:(NSInteger)row dropOperation:(NSTableViewDropOperation)operation {
    NSString *identifier = [info.draggingPasteboard stringForType:TrackDragType];
    NSInteger end = (NSInteger)self.tracks.count;
    if (info.draggingSource != tableView || !identifier.length || row < 0 || row > end ||
        operation != NSTableViewDropAbove) return NO;

    NSMutableDictionary *request = [@{@"command": @"move", @"id": identifier} mutableCopy];
    if (row < end) request[@"before"] = self.tracks[row][@"id"];
    [self sendCommand:request];
    return YES;
}

- (NSTableRowView *)tableView:(NSTableView *)tableView rowViewForRow:(NSInteger)row {
    TrackRow *view = [tableView makeViewWithIdentifier:@"TrackRow" owner:self];
    if (!view) {
        view = [[TrackRow alloc] initWithFrame:NSZeroRect];
        view.identifier = @"TrackRow";
    }
    return view;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    TrackCell *cell = [tableView makeViewWithIdentifier:@"TrackCell" owner:self];
    if (!cell) {
        cell = [[TrackCell alloc] initWithTarget:self removeAction:@selector(removeTrack:)];
        cell.identifier = @"TrackCell";
    }

    NSDictionary *track = self.tracks[row];
    BOOL current = [track[@"id"] isEqual:self.state[@"current"]];
    BOOL playing = current && [self.state[@"playing"] boolValue];
    cell.trackID = track[@"id"];
    cell.textField.stringValue = track[@"title"];
    cell.textField.toolTip = track[@"title"];
    cell.textField.font = [NSFont systemFontOfSize:13 weight:current ? NSFontWeightSemibold : NSFontWeightRegular];
    cell.indicator.image = current ? Icon(playing ? @"play.fill" : @"pause.fill", 13) : nil;
    cell.indicator.contentTintColor = playing ? NSColor.whiteColor : NSColor.secondaryLabelColor;
    cell.indicator.accessibilityLabel = current ? (playing ? @"Đang phát" : @"Đang tạm dừng") : nil;
    cell.removeButton.accessibilityLabel = [@"Xóa " stringByAppendingString:track[@"title"]];
    [cell updateRemoveVisibility];
    return cell;
}

- (void)activateTableRow:(NSTableView *)table {
    [self activateRow:table.clickedRow];
}

- (void)activateRow:(NSInteger)row {
    if (row >= 0 && row < (NSInteger)self.tracks.count) {
        [self sendCommand:@{@"command": @"play", @"id": self.tracks[row][@"id"]}];
    }
}

- (void)removeTrack:(NSButton *)sender {
    TrackCell *cell = (TrackCell *)sender.superview;
    if (cell.trackID) [self sendCommand:@{@"command": @"remove", @"id": cell.trackID}];
}

- (void)addTrack {
    if (self.showPicker) self.showPicker();
}

- (void)sendCommand:(NSDictionary *)command {
    if (self.send) self.send(command);
}

@end

@interface LoopWindow : NSPanel
@property (nonatomic, copy, nullable) void (^dismiss)(void);
@end

@implementation LoopWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender {
    if (self.dismiss) self.dismiss();
}

- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown && event.keyCode == 53) [self cancelOperation:nil];
    else [super sendEvent:event];
}
@end

@interface LoopPanelApp : NSObject <NSApplicationDelegate>
@property (nonatomic) NSRect anchor;
@property (nonatomic, strong) LoopWindow *window;
@property (nonatomic) CGFloat musicHeight;
@property (nonatomic, strong) LoopPanel *controller;
@property (nonatomic, strong) LoopChannel *channel;
@property (nonatomic, strong, nullable) LoopFocusWindow *focusWindow;
@property (nonatomic, strong, nullable) NSOpenPanel *picker;
@property (nonatomic, strong, nullable) id globalClickMonitor;
@property (nonatomic, strong, nullable) id localInputMonitor;
@property (nonatomic, strong, nullable) NSTimer *pointerTimer;
@property (nonatomic, strong, nullable) NSTimer *barMusicTimer;
@property (nonatomic) BOOL pointerWasInside;
// The list opened by resting the pointer on the music button closes again when the pointer leaves;
// a click on the button keeps it ("pinned").
@property (nonatomic) BOOL musicPinned;
@property (nonatomic) BOOL musicAnchoredToBar;
@property (nonatomic) BOOL musicHoverArmed;
@property (nonatomic, strong, nullable) NSDate *musicHoverSince, *musicLeftAt;
@property (nonatomic, strong) NSNumber *focusPresentation;
@end

@implementation LoopPanelApp

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    __weak LoopPanelApp *weakSelf = self;
    self.channel = [[LoopChannel alloc] initWithInput:NSFileHandle.fileHandleWithStandardInput
                                              output:NSFileHandle.fileHandleWithStandardOutput];
    [self.channel receive:^(NSDictionary *state) {
        LoopPanelApp *app = weakSelf;
        if (!app) return;
        if (!state || [state[@"close"] boolValue]) {
            [NSApp terminate:nil];
            return;
        }
        if (state[@"tracks"]) {
            app.controller.state = state;
            [app.controller refresh];
        }
        if (state[@"widgets"] || state[@"rules"] || state[@"widgetMessage"]) {
            [app.focusWindow refreshBackgroundSettings:state];
        }
        if (state[@"captureShortcut"]) [app.focusWindow showCaptureShortcut:state[@"captureShortcut"]];
        if (state[@"pillFrame"]) {
            NSRect pill = NSRectFromString(state[@"pillFrame"]);
            app.focusWindow.pillFrame = pill;
            BOOL barVisible = !NSIsEmptyRect(pill);
            // A session change can remove the list's anchor while the picker is up.
            if ((app.window.isVisible || app.picker) && app.musicAnchoredToBar != barVisible) {
                [app dismissMusic];
            } else if (app.window.isVisible && app.musicAnchoredToBar) {
                [app placeMusic];
            }
        }
        if (state[@"focus"]) [app.focusWindow refresh:state[@"focus"]];
        if (state[@"show"]) [app showFocusWindow:state];
        else if ([state[@"hide"] boolValue]) [app.focusWindow.window close];
        else if ([state[@"musicToggle"] boolValue]) [app toggleBarMusic];
        else if ([state[@"musicOpen"] boolValue] && !app.window.isVisible) [app openBarMusicPinned:NO];
    }];
    self.focusWindow = [[LoopFocusWindow alloc] initWithAnchor:self.anchor send:^(NSDictionary *request) {
        [weakSelf.channel send:request];
    } close:^{
        [weakSelf hideFocusWindow];
    }];
    self.focusWindow.window.level = NSFloatingWindowLevel;
    self.focusWindow.toggleMusic = ^{
        LoopPanelApp *app = weakSelf;
        if (app.window.isVisible && !app.musicPinned && !app.picker) {
            app.musicPinned = YES;
        } else if (app.window.isVisible || app.picker) {
            [app dismissMusic];
        } else {
            [app showMusic];
        }
    };

    self.window = [[LoopWindow alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, 220)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"Loop";
    // The track list lies over the Pomodoro window.
    self.window.level = self.focusWindow.window.level + 1;
    // The panel is solid black. Clear the window only beyond the rounded corners.
    self.window.opaque = NO;
    self.window.backgroundColor = NSColor.clearColor;
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.hasShadow = NO;
    self.window.hidesOnDeactivate = NO;
    self.window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                     NSWindowCollectionBehaviorFullScreenAuxiliary;

    self.controller = [LoopPanel new];
    self.controller.resize = ^(CGFloat height) {
        LoopPanelApp *app = weakSelf;
        app.musicHeight = height;
        if (app.window.isVisible) [app placeMusic];
    };
    self.controller.send = ^(NSDictionary *request) { [weakSelf.channel send:request]; };
    self.controller.showPicker = ^{ [weakSelf chooseFile]; };
    self.window.dismiss = ^{ [weakSelf dismissMusic]; };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSWindowDidMoveNotification, NSWindowDidResizeNotification, NSWindowDidChangeScreenNotification]) {
        [center addObserver:self selector:@selector(focusFrameChanged:) name:name object:self.focusWindow.window];
    }
    [center addObserver:self selector:@selector(focusFrameChanged:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
    [self.channel send:@{@"ready": @YES}];
}

- (void)showMusic {
    self.musicAnchoredToBar = NO;
    self.musicPinned = YES;
    [self presentMusicKeyed:YES];
}

- (void)openBarMusicPinned:(BOOL)pinned {
    LoopFocusWindow *focus = self.focusWindow;
    if (NSIsEmptyRect(focus.pillFrame) || [self musicIsBusy]) return;
    if (focus.window.isVisible) {
        if ([focus typingOutsideTask]) return;
        [focus finishTaskEditing];
        [focus.window close];
    }
    self.musicAnchoredToBar = YES;
    self.musicPinned = pinned;
    [self presentMusicKeyed:pinned];
}

- (void)toggleBarMusic {
    if (NSIsEmptyRect(self.focusWindow.pillFrame) || [self musicIsBusy]) return;
    if (!self.window.isVisible) {
        [self openBarMusicPinned:YES];
    } else if (self.musicPinned) {
        [self dismissMusic];
    } else {
        self.musicPinned = YES;
        [self.window makeKeyWindow];
        [self.channel send:@{@"musicShown": @YES, @"musicPinned": @(self.musicPinned)}];
    }
}

- (void)presentMusicKeyed:(BOOL)keyed {
    if (!self.window.contentViewController) {
        self.window.contentViewController = self.controller;
        self.window.initialFirstResponder = self.controller.table;
    }
    [self.controller refresh];
    [self placeMusic];
    [self.window orderFrontRegardless];
    // A hovered list leaves the keyboard where it was.
    if (keyed) [self.window makeKeyWindow];
    self.pointerWasInside = [self containsPointer:NSEvent.mouseLocation];
    if (self.musicAnchoredToBar) {
        if (!self.localInputMonitor) [self monitorInput];
        if (!self.barMusicTimer) {
            __weak LoopPanelApp *weakSelf = self;
            self.barMusicTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
                [weakSelf checkBarMusic];
            }];
        }
        [self.channel send:@{@"musicShown": @YES, @"musicPinned": @(self.musicPinned)}];
    }
}

- (void)stopBarMusicTimer {
    [self.barMusicTimer invalidate];
    self.barMusicTimer = nil;
}

- (void)dismissMusic {
    self.musicPinned = NO;
    self.musicHoverSince = self.musicLeftAt = nil;
    // Resting on the button after closing it must not open the list again.
    self.musicHoverArmed = !NSPointInRect(NSEvent.mouseLocation, self.focusWindow.musicButtonRect);
    NSOpenPanel *picker = self.picker;
    self.picker = nil;
    [picker cancel:nil];
    BOOL wasKey = self.window.isKeyWindow;
    [self.window orderOut:nil];
    [self stopBarMusicTimer];
    if (self.musicAnchoredToBar) [self.channel send:@{@"musicShown": @NO}];
    self.musicAnchoredToBar = NO;
    if (wasKey && NSApp.isActive) [self.focusWindow.window makeKeyWindow];
    // Explicit dismissal leaves Pomodoro open even when the pointer is over the list or another app.
    self.pointerWasInside = [self.focusWindow containsPointer:NSEvent.mouseLocation];
}

- (BOOL)musicIsBusy {
    return self.picker || self.controller.draggingTrack;
}

- (BOOL)containsPointer:(NSPoint)point {
    if ([self.focusWindow containsPointer:point]) return YES;
    if (!self.window.isVisible) return NO;
    NSRect music = self.window.frame, focus = self.focusWindow.window.frame;
    if (NSPointInRect(point, music)) return YES;
    CGFloat left = MIN(NSMaxX(music), NSMaxX(focus)), right = MAX(NSMinX(music), NSMinX(focus));
    CGFloat bottom = MAX(NSMinY(music), NSMinY(focus)), top = MIN(NSMaxY(music), NSMaxY(focus));
    return right > left && top > bottom && NSPointInRect(point, NSMakeRect(left, bottom, right - left, top - bottom));
}

- (NSRect)musicAnchorRect {
    return self.musicAnchoredToBar ? LoopPillNoteRect(self.focusWindow.pillFrame) : self.focusWindow.musicButtonRect;
}

// The button, the list, and the strip between them, which the pointer crosses on its way.
- (BOOL)pointerNearMusic:(NSPoint)point {
    // The list hangs from the bar: while the pointer is anywhere on the bar the window gets its turn to switch.
    if (self.musicAnchoredToBar && self.window.isVisible && [self pointer:point nearList:self.window.frame button:self.focusWindow.pillFrame]) return YES;
    return [self pointer:point nearList:self.window.frame button:self.musicAnchorRect];
}

- (BOOL)pointer:(NSPoint)point nearList:(NSRect)list button:(NSRect)button {
    if (NSPointInRect(point, button)) return YES;
    if (!self.window.isVisible) return NO;
    if (NSPointInRect(point, list)) return YES;
    CGFloat left = MIN(NSMaxX(list), NSMaxX(button)), right = MAX(NSMinX(list), NSMinX(button));
    CGFloat bottom = MIN(NSMinY(list), NSMinY(button)), top = MAX(NSMaxY(list), NSMaxY(button));
    if (right > left && NSPointInRect(point, NSMakeRect(left, bottom, right - left, top - bottom))) return YES;
    // A list below or above the note: bridge the strip over the width they share.
    CGFloat sharedLeft = MAX(NSMinX(list), NSMinX(button)), sharedRight = MIN(NSMaxX(list), NSMaxX(button));
    CGFloat low = MIN(NSMaxY(list), NSMaxY(button)), high = MAX(NSMinY(list), NSMinY(button));
    return sharedRight > sharedLeft && high > low && NSPointInRect(point, NSMakeRect(sharedLeft, low, sharedRight - sharedLeft, high - low));
}

- (void)checkMusicLeave:(NSPoint)point {
    if (self.musicPinned || [self pointerNearMusic:point]) {
        self.musicLeftAt = nil;
    } else if (!self.musicLeftAt) {
        self.musicLeftAt = NSDate.date;
    } else if (-self.musicLeftAt.timeIntervalSinceNow >= MusicLeaveDelay && !NSEvent.pressedMouseButtons) {
        [self dismissMusic];
    }
}

- (void)checkBarMusic {
    if (!self.window.isVisible || !self.musicAnchoredToBar) return;
    if ([self musicIsBusy] || self.musicPinned || NSEvent.pressedMouseButtons) {
        self.musicLeftAt = nil;
        return;
    }
    [self checkMusicLeave:NSEvent.mouseLocation];
}

// Resting on the music button opens the list; leaving the button and the list closes a list that was not clicked.
- (void)checkMusicHover:(NSPoint)point {
    if (self.focusWindow.musicButtonHidden) {
        self.musicHoverSince = nil;
        return;
    }
    BOOL onButton = NSPointInRect(point, self.focusWindow.musicButtonRect);
    if (!onButton) self.musicHoverArmed = YES;
    if (!self.window.isVisible) {
        if (!onButton || !self.musicHoverArmed || LoopScreenshotInProgress()) {
            self.musicHoverSince = nil;
        } else if (!self.musicHoverSince) {
            self.musicHoverSince = NSDate.date;
        } else if (-self.musicHoverSince.timeIntervalSinceNow >= MusicHoverDelay) {
            self.musicHoverSince = nil;
            self.musicPinned = NO;
            [self presentMusicKeyed:NO];
        }
        return;
    }
    [self checkMusicLeave:point];
}

- (void)checkFocusPointer {
    LoopFocusWindow *focus = self.focusWindow;
    if (!focus.window.isVisible || [self musicIsBusy]) return;
    NSPoint point = NSEvent.mouseLocation;
    [self checkMusicHover:point];
    if ([self containsPointer:point]) {
        self.pointerWasInside = YES;
    } else if (self.pointerWasInside && ![focus preventsPointerCloseAtPoint:point] && !LoopScreenshotInProgress()) {
        [focus closeFromPointer];
    }
}

- (void)placeMusic {
    NSRect button = self.musicAnchorRect;
    NSScreen *screen = self.focusWindow.window.screen ?: NSScreen.mainScreen;
    if (self.musicAnchoredToBar) {
        NSPoint center = NSMakePoint(NSMidX(button), NSMidY(button));
        for (NSScreen *candidate in NSScreen.screens) {
            if (!NSPointInRect(center, candidate.frame)) continue;
            screen = candidate;
            break;
        }
    }
    if (!screen) return;
    NSRect bounds = screen.visibleFrame;
    CGFloat width = MIN(PanelWidth, NSWidth(bounds)), height = MIN(self.musicHeight, NSHeight(bounds));
    CGFloat x, y;
    if (self.musicAnchoredToBar) {
        x = MAX(NSMinX(bounds), MIN(NSMinX(button), NSMaxX(bounds) - width));
        y = NSMinY(button) - MusicGap - height;
        if (y < NSMinY(bounds)) y = NSMaxY(button) + MusicGap;
    } else {
        // Beside the window's music button, with the bottoms aligned.
        x = NSMinX(button) - MusicGap - width;
        if (x < NSMinX(bounds)) x = MIN(NSMaxX(button) + MusicGap, NSMaxX(bounds) - width);
        y = NSMinY(button);
    }
    y = MAX(NSMinY(bounds), MIN(y, NSMaxY(bounds) - height));
    NSRect frame = NSMakeRect(x, y, width, height);
    if (!NSEqualRects(frame, self.window.frame)) [self.window setFrame:frame display:YES];
}

- (void)focusFrameChanged:(NSNotification *)notification {
    if (self.window.isVisible) [self placeMusic];
    // Resizing a page can leave the pointer below the window without a mouse move.
    if ([notification.name isEqual:NSWindowDidResizeNotification] && ![self containsPointer:NSEvent.mouseLocation]) {
        self.pointerWasInside = NO;
    }
}

- (void)monitorInput {
    __weak LoopPanelApp *weakSelf = self;
    NSEventMask clicks = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    self.globalClickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:clicks handler:^(NSEvent *event) {
        [weakSelf outsideClick:event];
    }];
    self.localInputMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:clicks | NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        LoopPanelApp *app = weakSelf;
        if (event.type != NSEventTypeKeyDown) {
            [app outsideClick:event];
        } else if (event.window.isKeyWindow && (event.window == app.focusWindow.window || event.window == app.window)) {
            NSEventModifierFlags modifiers = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagShift |
                NSEventModifierFlagOption | NSEventModifierFlagControl);
            if (modifiers == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers.lowercaseString isEqual:@"q"]) {
                [app.channel send:@{@"command": @"quit"}];
                return nil;
            }
        }
        return event;
    }];
}

- (void)outsideClick:(NSEvent *)event {
    if (!self.window.isVisible || [self musicIsBusy]) return;
    NSPoint point = event.locationInWindow;
    if (event.window) point = [event.window convertPointToScreen:point];
    // The list covers part of the Pomodoro window, so a click elsewhere there closes it too.
    if (NSPointInRect(point, self.window.frame) || NSPointInRect(point, self.musicAnchorRect)) return;
    if (!LoopScreenshotInProgress()) [self dismissMusic];
}

- (void)showFocusWindow:(NSDictionary *)state {
    self.focusPresentation = state[@"presentation"];
    NSWindow *window = self.focusWindow.window;
    BOOL wasVisible = window.isVisible;
    if ([state[@"music"] boolValue] && !NSIsEmptyRect(self.focusWindow.pillFrame)) {
        [self openBarMusicPinned:YES];
        if (!wasVisible) [self.channel send:@{@"hidden": self.focusPresentation}];
        return;
    }
    // The list and the window would overlap below the bar, so the window wins, pinned or not.
    if (self.musicAnchoredToBar && self.window.isVisible) [self dismissMusic];
    self.musicHoverArmed = !NSPointInRect(NSEvent.mouseLocation, self.focusWindow.musicButtonRect);
    [self.focusWindow showTab:[state[@"show"] integerValue] atAnchor:NSRectFromString(state[@"anchor"])];
    // This helper starts in the background, so macOS may refuse to bring it forward. Without this the window
    // opens behind the app in front.
    if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES];
    [window orderFrontRegardless];
    if (!wasVisible) [window makeFirstResponder:window.initialFirstResponder];
    [window makeKeyWindow];
    if ([state[@"music"] boolValue]) [self showMusic];
    self.pointerWasInside = [state[@"pointerWasInside"] boolValue] || [self containsPointer:NSEvent.mouseLocation];
    if (!self.localInputMonitor) [self monitorInput];
    if (!self.pointerTimer) {
        __weak LoopPanelApp *weakSelf = self;
        self.pointerTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
            [weakSelf checkFocusPointer];
        }];
        self.pointerTimer.tolerance = 0.01;
    }
}

- (void)hideFocusWindow {
    if (!self.focusWindow.window.isVisible) return;
    NSNumber *presentation = self.focusPresentation;
    [self.pointerTimer invalidate];
    self.pointerTimer = nil;
    if (!self.musicAnchoredToBar) [self dismissMusic];
    [self.focusWindow hide];
    if (NSApp.isActive) [NSApp deactivate];
    [self.channel send:@{@"hidden": presentation}];
}

- (void)chooseFile {
    if (self.picker) return;
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.title = @"Thêm nhạc";
    picker.prompt = @"Thêm";
    picker.allowedContentTypes = @[UTTypeAudio];
    picker.canChooseDirectories = NO;
    picker.canChooseFiles = YES;
    picker.allowsMultipleSelection = NO;
    picker.showsTagField = NO;
    picker.level = NSModalPanelWindowLevel;
    self.picker = picker;

    [self.window orderOut:nil];
    if (self.musicAnchoredToBar) {
        [self stopBarMusicTimer];
        [self.channel send:@{@"musicShown": @NO}];
    }
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];

    __weak LoopPanelApp *weakSelf = self;
    __weak NSOpenPanel *weakPicker = picker;
    [picker beginWithCompletionHandler:^(NSModalResponse result) {
        LoopPanelApp *app = weakSelf;
        if (!app.picker || app.picker != weakPicker) return;
        NSString *path = app.picker.URL.path;
        if (result == NSModalResponseOK && path) {
            [app.channel send:@{@"command": @"add", @"path": path}];
        }
        app.picker = nil;
        app.musicPinned = YES;
        [app presentMusicKeyed:YES];
    }];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self.pointerTimer invalidate];
    [self stopBarMusicTimer];
    if (self.globalClickMonitor) [NSEvent removeMonitor:self.globalClickMonitor];
    if (self.localInputMonitor) [NSEvent removeMonitor:self.localInputMonitor];
    [self.channel close];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 1;
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) LoopPanelApp *delegate = [LoopPanelApp new];
        delegate.anchor = NSRectFromString(@(argv[1]));
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
