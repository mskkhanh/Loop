#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LoopPlayback.h"
#import "LoopCaptureStatus.h"
#import "LoopChannel.h"
#import "LoopFocusWindow.h"

static const CGFloat PanelWidth = 318;
static const CGFloat RowHeight = 32;
static const CGFloat HeaderHeight = 44;
static NSPasteboardType const TrackDragType = @"com.mskkhanh.Loop.playlist-track";

static NSImage *Icon(NSString *name) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *configuration =
        [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium];
    return [image imageWithSymbolConfiguration:configuration];
}

static NSButton *IconButton(NSString *symbol, NSString *label, id target, SEL action) {
    NSButton *button = [NSButton buttonWithImage:Icon(symbol) target:target action:action];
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

static NSString *ModeTitle(LoopRepeatMode mode) {
    switch (mode) {
        case LoopRepeatOff: return @"Phát một lượt";
        case LoopRepeatList: return @"Lặp danh sách";
        case LoopRepeatTrack: return @"Lặp từng bài";
    }
    return @"Phát một lượt";
}

static NSString *ModeSymbol(LoopRepeatMode mode) {
    switch (mode) {
        case LoopRepeatOff: return @"arrow.right";
        case LoopRepeatList: return @"repeat";
        case LoopRepeatTrack: return @"repeat.1";
    }
    return @"arrow.right";
}

@interface TrackTable : NSTableView
@property (nonatomic, copy) void (^removeSelection)(NSInteger);
@end

@implementation TrackTable
- (void)keyDown:(NSEvent *)event {
    if (self.selectedRow >= 0 && (event.keyCode == 51 || event.keyCode == 117)) {
        if (self.removeSelection) self.removeSelection(self.selectedRow);
        return;
    }
    if (self.selectedRow >= 0 && (event.keyCode == 36 || event.keyCode == 49 || event.keyCode == 76)) {
        [NSApp sendAction:self.action to:self.target from:self];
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
@property (nonatomic, copy) void (^resize)(NSSize);
@property (nonatomic, copy) void (^showPicker)(void);
@property (nonatomic, copy) void (^showFocus)(void);
@property (nonatomic, strong) TrackTable *table;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) NSTextField *emptyLabel;
@property (nonatomic, strong) NSTextField *messageLabel;
@property (nonatomic, strong) NSLayoutConstraint *messageHeight;
@property (nonatomic, strong) NSButton *playButton;
@property (nonatomic, strong) NSButton *modeButton;
@property (nonatomic, copy) NSArray<NSDictionary *> *tracks;
@property (nonatomic, strong, nullable) NSMenu *trackingMenu;
@property (nonatomic, readonly) BOOL draggingTrack;
- (void)refresh;
@end

@implementation LoopPanel

- (void)loadView {
    self.view = [[LoopSurface alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, 220)];
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.view.wantsLayer = YES;
    self.playButton = IconButton(@"play.fill", @"Phát", self, @selector(togglePlayback));

    self.modeButton = IconButton(@"repeat", @"Chế độ phát", self, @selector(chooseMode:));
    self.modeButton.title = @"";
    self.modeButton.imagePosition = NSImageOnly;
    self.modeButton.toolTip = nil;
    self.modeButton.contentTintColor = NSColor.whiteColor;

    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow
                     forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *addButton = IconButton(@"plus", @"Thêm một tệp nhạc", self, @selector(addTrack));
    NSButton *moreButton = IconButton(@"ellipsis", @"Tùy chọn Loop", self, @selector(showOptions:));

    NSStackView *header = [NSStackView stackViewWithViews:@[
        self.playButton, self.modeButton, spacer, addButton, moreButton,
    ]];
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = 3;
    header.translatesAutoresizingMaskIntoConstraints = NO;

    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    divider.translatesAutoresizingMaskIntoConstraints = NO;

    self.table = [[TrackTable alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, RowHeight)];
    self.table.headerView = nil;
    self.table.backgroundColor = NSColor.clearColor;
    self.table.rowHeight = RowHeight;
    self.table.intercellSpacing = NSZeroSize;
    self.table.style = NSTableViewStylePlain;
    self.table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.target = self;
    self.table.action = @selector(activateTableRow:);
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

    self.scroll = [NSScrollView new];
    self.scroll.drawsBackground = NO;
    self.scroll.hasVerticalScroller = YES;
    self.scroll.autohidesScrollers = YES;
    self.scroll.documentView = self.table;
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;

    self.emptyLabel = [NSTextField labelWithString:@"Chưa có bài nào"];
    self.emptyLabel.textColor = NSColor.secondaryLabelColor;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.messageLabel = [NSTextField wrappingLabelWithString:@""];
    self.messageLabel.maximumNumberOfLines = 2;
    self.messageLabel.textColor = NSColor.secondaryLabelColor;
    self.messageLabel.font = [NSFont systemFontOfSize:11];
    self.messageLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.messageHeight = [self.messageLabel.heightAnchor constraintEqualToConstant:0];

    for (NSView *view in @[header, divider, self.scroll, self.emptyLabel, self.messageLabel]) {
        [self.view addSubview:view];
    }

    [NSLayoutConstraint activateConstraints:@[
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:10],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],
        [header.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:4],
        [header.heightAnchor constraintEqualToConstant:36],
        [self.modeButton.heightAnchor constraintEqualToConstant:28],
        [divider.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [divider.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [divider.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [divider.heightAnchor constraintEqualToConstant:1],
        [self.scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:HeaderHeight],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.messageLabel.topAnchor constant:-3],
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.scroll.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.scroll.centerYAnchor],
        [self.messageLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [self.messageLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [self.messageLabel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-4],
        self.messageHeight,
    ]];
    [self refresh];
}

- (void)refresh {
    if (!self.isViewLoaded || self.draggingTrack) return;
    NSUInteger previousCount = self.tracks.count;
    self.tracks = self.state[@"tracks"] ?: @[];
    self.table.allowsEmptySelection = YES;
    [self.table reloadData];
    self.emptyLabel.hidden = self.tracks.count != 0;
    self.scroll.hidden = self.tracks.count == 0;
    self.playButton.enabled = self.tracks.count != 0;
    self.playButton.image = Icon([self.state[@"playing"] boolValue] ? @"pause.fill" : @"play.fill");
    self.playButton.accessibilityLabel = [self.state[@"playing"] boolValue] ? @"Tạm dừng" : @"Phát";
    self.playButton.toolTip = @"Phát / Tạm dừng (⌥⌘1)";

    LoopRepeatMode mode = [self.state[@"mode"] integerValue];
    self.modeButton.image = Icon(ModeSymbol(mode));
    self.modeButton.accessibilityLabel = [@"Chế độ phát, " stringByAppendingString:ModeTitle(mode)];

    NSString *message = self.state[@"message"];
    if (!message.length) message = nil;
    self.messageLabel.stringValue = message ?: @"";
    self.messageLabel.hidden = message == nil;
    self.messageHeight.constant = message ? 28 : 0;
    CGFloat rowsHeight = self.tracks.count ? self.tracks.count * RowHeight : 50;
    if (self.resize) self.resize(NSMakeSize(PanelWidth, HeaderHeight + rowsHeight + self.messageHeight.constant + 7));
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
    NSString *symbol = [self.state[@"mode"] integerValue] == LoopRepeatOff ? @"play.fill" : ModeSymbol([self.state[@"mode"] integerValue]);
    cell.trackID = track[@"id"];
    cell.textField.stringValue = track[@"title"];
    cell.textField.toolTip = track[@"title"];
    cell.textField.font = [NSFont systemFontOfSize:13 weight:current ? NSFontWeightSemibold : NSFontWeightRegular];
    cell.indicator.image = current ? Icon(playing ? symbol : @"pause.fill") : nil;
    cell.indicator.contentTintColor = playing ? NSColor.whiteColor : NSColor.secondaryLabelColor;
    cell.indicator.accessibilityLabel = current ? (playing ? @"Đang phát" : @"Đang tạm dừng") : nil;
    cell.removeButton.accessibilityLabel = [@"Xóa " stringByAppendingString:track[@"title"]];
    [cell updateRemoveVisibility];
    return cell;
}

- (void)activateTableRow:(NSTableView *)table {
    NSInteger row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow;
    if (row >= 0 && row < (NSInteger)self.tracks.count) {
        [self sendCommand:@{@"command": @"play", @"id": self.tracks[row][@"id"]}];
    }
}

- (void)removeTrack:(NSButton *)sender {
    TrackCell *cell = (TrackCell *)sender.superview;
    if (cell.trackID) [self sendCommand:@{@"command": @"remove", @"id": cell.trackID}];
}

- (void)togglePlayback {
    [self sendCommand:@{@"command": @"toggle"}];
}

- (void)chooseMode:(NSButton *)sender {
    NSMenu *menu = [NSMenu new];
    for (LoopRepeatMode mode = LoopRepeatOff; mode <= LoopRepeatTrack; mode++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:ModeTitle(mode)
                                                     action:@selector(setMode:) keyEquivalent:@""];
        item.target = self;
        item.tag = mode;
        item.state = [self.state[@"mode"] integerValue] == mode ? NSControlStateValueOn : NSControlStateValueOff;
        item.image = Icon(ModeSymbol(mode));
        [menu addItem:item];
    }
    [self showMenu:menu fromButton:sender];
}

- (void)setMode:(NSMenuItem *)sender {
    [self sendCommand:@{@"command": @"mode", @"mode": @(sender.tag)}];
}

- (void)showOptions:(NSButton *)sender {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *focus = [menu addItemWithTitle:@"Pomodoro…"
                                        action:@selector(openFocus) keyEquivalent:@""];
    focus.image = Icon(@"timer");
    focus.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *restore = [menu addItemWithTitle:@"Khôi phục âm nền có sẵn"
                                         action:@selector(restoreSounds) keyEquivalent:@""];
    restore.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit = [menu addItemWithTitle:@"Thoát Loop" action:@selector(quit) keyEquivalent:@"q"];
    quit.target = self;
    [self showMenu:menu fromButton:sender];
}

- (void)showMenu:(NSMenu *)menu fromButton:(NSButton *)button {
    self.trackingMenu = menu;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, -1) inView:button];
    self.trackingMenu = nil;
}

- (void)openFocus {
    if (self.showFocus) self.showFocus();
}

- (void)restoreSounds {
    [self sendCommand:@{@"command": @"restore"}];
}

- (void)addTrack {
    if (self.showPicker) self.showPicker();
}

- (void)quit {
    [self sendCommand:@{@"command": @"quit"}];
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
    else [NSApp terminate:nil];
}

- (void)sendEvent:(NSEvent *)event {
    if (self.dismiss && event.type == NSEventTypeKeyDown && event.keyCode == 53) [self cancelOperation:nil];
    else [super sendEvent:event];
}
@end

@interface LoopPanelApp : NSObject <NSApplicationDelegate>
@property (nonatomic) NSRect anchor;
@property (nonatomic) BOOL focusMode;
@property (nonatomic, strong) LoopWindow *window;
@property (nonatomic, strong) LoopPanel *controller;
@property (nonatomic, strong) LoopChannel *channel;
@property (nonatomic, strong, nullable) LoopFocusWindow *focusWindow;
@property (nonatomic, strong, nullable) NSOpenPanel *picker;
@property (nonatomic, strong, nullable) id globalClickMonitor;
@property (nonatomic, strong, nullable) id localClickMonitor;
@property (nonatomic, strong, nullable) NSTimer *pointerTimer;
@property (nonatomic) BOOL pointerWasInside;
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
            if (!app.focusMode && !app.window.contentViewController) {
                [app showMusic];
                [app watchPointer];
            } else [app.controller refresh];
        }
        if (state[@"widgets"] || state[@"rules"] || state[@"widgetMessage"]) {
            [app.focusWindow refreshBackgroundSettings:state];
        }
        if (state[@"captureShortcut"]) [app.focusWindow showCaptureShortcut:state[@"captureShortcut"]];
        if (state[@"pillFrame"]) app.focusWindow.pillFrame = NSRectFromString(state[@"pillFrame"]);
        if (state[@"focus"]) [app.focusWindow refresh:state[@"focus"]];
        if (state[@"show"]) [app showFocusWindow:state];
        else if ([state[@"hide"] boolValue]) [app.focusWindow.window close];
    }];
    if (self.focusMode) {
        self.focusWindow = [[LoopFocusWindow alloc] initWithAnchor:self.anchor send:^(NSDictionary *request) {
            [weakSelf.channel send:request];
        } close:^{
            [weakSelf hideFocusWindow];
        }];
        self.focusWindow.window.level = NSFloatingWindowLevel;
        self.focusWindow.toggleMusic = ^{
            LoopPanelApp *app = weakSelf;
            if (app.window.isVisible || app.picker) [app dismissMusic];
            else [app showMusic];
        };
    }

    self.window = [[LoopWindow alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, 220)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"Loop";
    self.window.level = NSPopUpMenuWindowLevel;
    // The panel is solid black. Clear the window only beyond the rounded corners.
    self.window.opaque = NO;
    self.window.backgroundColor = NSColor.clearColor;
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.window.hasShadow = NO;
    self.window.hidesOnDeactivate = NO;
    self.window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                     NSWindowCollectionBehaviorFullScreenAuxiliary;

    self.controller = [LoopPanel new];
    self.controller.resize = ^(NSSize size) { [weakSelf placeWindow:size]; };
    self.controller.send = ^(NSDictionary *request) { [weakSelf.channel send:request]; };
    self.controller.showPicker = ^{ [weakSelf chooseFile]; };
    self.controller.showFocus = ^{
        LoopPanelApp *app = weakSelf;
        if (app.focusMode) [app dismissMusic];
        else {
            [app.window orderOut:nil];
            [app.channel send:@{@"command": @"focusShow"}];
        }
    };
    if (self.focusMode) self.window.dismiss = ^{ [weakSelf dismissMusic]; };
    [self.channel send:@{@"ready": @YES}];
}

- (void)showMusic {
    if (!self.window.contentViewController) {
        self.window.contentViewController = self.controller;
        self.window.initialFirstResponder = self.controller.table;
        [self monitorOutsideClicks];
    }
    [self.controller refresh];
    [self presentWindow];
}

- (void)dismissMusic {
    [self.controller.trackingMenu cancelTracking];
    NSOpenPanel *picker = self.picker;
    self.picker = nil;
    [picker cancel:nil];
    BOOL wasKey = self.window.isKeyWindow;
    [self.window orderOut:nil];
    if (wasKey && NSApp.isActive) [self.focusWindow.window makeKeyWindow];
    // Explicit dismissal leaves Pomodoro open even when the pointer is over the list or another app.
    self.pointerWasInside = [self.focusWindow containsPointer:NSEvent.mouseLocation];
}

- (void)presentWindow {
    [self.window orderFrontRegardless];
    [self.window makeKeyWindow];
    NSPoint point = NSEvent.mouseLocation;
    self.pointerWasInside = NSPointInRect(point, self.window.frame) || [self.focusWindow containsPointer:point];
}

- (BOOL)musicIsBusy {
    return self.picker || self.controller.trackingMenu || self.controller.draggingTrack;
}

- (void)watchPointer {
    __weak LoopPanelApp *weakSelf = self;
    // Start closing on mouse exit only after the pointer has actually reached the panel.
    // This leaves enough room to move from the menu bar icon to the list.
    self.pointerTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        LoopPanelApp *app = weakSelf;
        if (app.focusMode) {
            [app checkFocusPointer];
            return;
        }
        if ([app musicIsBusy] || !app.window.isVisible) return;

        if (NSPointInRect(NSEvent.mouseLocation, app.window.frame)) {
            app.pointerWasInside = YES;
        } else if (app.pointerWasInside && !LoopScreenshotInProgress()) {
            [NSApp terminate:nil];
        }
    }];
    self.pointerTimer.tolerance = 0.01;
}

- (void)checkFocusPointer {
    LoopFocusWindow *focus = self.focusWindow;
    if (!focus.window.isVisible || [self musicIsBusy]) return;
    NSPoint point = NSEvent.mouseLocation;
    if ([focus containsPointer:point] || (self.window.isVisible && NSPointInRect(point, self.window.frame))) {
        self.pointerWasInside = YES;
    } else if (self.pointerWasInside && ![focus preventsPointerCloseAtPoint:point] && !LoopScreenshotInProgress()) {
        [focus.window close];
    }
}

- (void)placeWindow:(NSSize)size {
    NSRect anchor = self.focusMode ? self.focusWindow.musicAnchor : self.anchor;
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) {
        BOOL matches = self.focusMode ? NSPointInRect(NSMakePoint(NSMidX(anchor), NSMidY(anchor)), candidate.frame) :
            NSIntersectsRect(candidate.frame, anchor);
        if (matches) {
            screen = candidate;
            break;
        }
    }
    NSRect bounds = screen.visibleFrame;
    CGFloat x = MIN(NSMaxX(bounds) - size.width - 4, MAX(NSMinX(bounds) + 4, NSMidX(anchor) - size.width / 2));
    CGFloat bottom = NSMinY(bounds) + 4;
    CGFloat top = MIN(NSMaxY(bounds), NSMinY(anchor) - 3);
    if (self.focusMode) {
        CGFloat above = MAX(bottom, NSMaxY(anchor) + 3);
        CGFloat roomAbove = NSMaxY(bounds) - 4 - above;
        if (top - bottom < size.height && roomAbove > top - bottom) {
            [self.window setFrame:NSMakeRect(x, above, size.width, MIN(size.height, roomAbove)) display:YES];
            return;
        }
    } else if (top - bottom < HeaderHeight + RowHeight + 7) top = NSMaxY(bounds);
    size.height = MIN(size.height, top - bottom);
    [self.window setFrame:NSMakeRect(x, top - size.height, size.width, size.height) display:YES];
}

- (void)monitorOutsideClicks {
    __weak LoopPanelApp *weakSelf = self;
    NSEventMask clicks = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    self.globalClickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:clicks handler:^(NSEvent *event) {
        [weakSelf outsideClick:event];
    }];
    if (self.focusMode) {
        self.localClickMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:clicks handler:^NSEvent *(NSEvent *event) {
            [weakSelf outsideClick:event];
            return event;
        }];
    }
}

- (void)outsideClick:(NSEvent *)event {
    if (!self.window.isVisible || [self musicIsBusy]) return;
    NSPoint point = event.locationInWindow;
    if (event.window) point = [event.window convertPointToScreen:point];
    NSRect anchor = self.focusMode ? self.focusWindow.musicAnchor : self.anchor;
    if (NSPointInRect(point, self.window.frame) || NSPointInRect(point, anchor) || LoopScreenshotInProgress()) return;
    if (self.focusMode) [self dismissMusic];
    else [NSApp terminate:nil];
}

- (void)showFocusWindow:(NSDictionary *)state {
    self.focusPresentation = state[@"presentation"];
    [self.focusWindow showTab:[state[@"show"] integerValue]];
    NSWindow *window = self.focusWindow.window;
    if (window.isVisible) return;
    // This helper starts in the background, so macOS may refuse to bring it forward. Without this the window
    // opens behind the app in front.
    [NSApp activateIgnoringOtherApps:YES];
    [window orderFrontRegardless];
    [window makeFirstResponder:window.initialFirstResponder];
    [window makeKeyWindow];
    self.pointerWasInside = [state[@"pointerWasInside"] boolValue] || [self.focusWindow containsPointer:NSEvent.mouseLocation];
    [self watchPointer];
}

- (void)hideFocusWindow {
    if (!self.focusWindow.window.isVisible) return;
    NSNumber *presentation = self.focusPresentation;
    [self.pointerTimer invalidate];
    self.pointerTimer = nil;
    [self dismissMusic];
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
    if (self.focusMode) picker.level = NSModalPanelWindowLevel;
    self.picker = picker;

    [self.window orderOut:nil];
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
        [app presentWindow];
    }];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [self.pointerTimer invalidate];
    if (self.globalClickMonitor) [NSEvent removeMonitor:self.globalClickMonitor];
    if (self.localClickMonitor) [NSEvent removeMonitor:self.localClickMonitor];
    [self.channel close];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 2 || argc > 3) return 1;
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) LoopPanelApp *delegate = [LoopPanelApp new];
        delegate.anchor = NSRectFromString(@(argv[1]));
        delegate.focusMode = argc == 3 && strcmp(argv[2], "--focus") == 0;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
