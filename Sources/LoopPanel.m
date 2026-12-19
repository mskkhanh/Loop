#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <libproc.h>
#import "LoopPlayback.h"
#import "LoopChannel.h"
#import "LoopFocusWindow.h"
#import "LoopSettings.h"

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
@property (nonatomic, copy) void (^showSettings)(void);
@property (nonatomic, copy) void (^showFocus)(void);
@property (nonatomic, strong) TrackTable *table;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) NSTextField *emptyLabel;
@property (nonatomic, strong) NSTextField *messageLabel;
@property (nonatomic, strong) NSLayoutConstraint *messageHeight;
@property (nonatomic, strong) NSButton *playButton;
@property (nonatomic, strong) NSButton *modeButton;
@property (nonatomic, copy) NSArray<NSDictionary *> *tracks;
@property (nonatomic, readonly) BOOL showingMenu;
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
    NSMenuItem *capture = [menu addItemWithTitle:@"Chụp màn hình…"
                                       action:@selector(startCapture) keyEquivalent:@""];
    capture.image = Icon(@"viewfinder");
    capture.target = self;
    NSMenuItem *focus = [menu addItemWithTitle:@"Pomodoro…"
                                        action:@selector(openFocus) keyEquivalent:@""];
    focus.image = Icon(@"timer");
    focus.target = self;
    NSMenuItem *settings = [menu addItemWithTitle:@"Tiến trình nền…"
                                        action:@selector(openBackgroundSettings) keyEquivalent:@""];
    settings.target = self;
    NSInteger emoji = [self.state[@"emoji"] integerValue];   // 0 off, 1 on, 2 waiting for the macOS permission
    NSMenuItem *emojiItem = [menu addItemWithTitle:emoji == 2 ? @"Bảng emoji khi gõ : (chờ quyền Trợ năng)" : @"Bảng emoji khi gõ :"
                                            action:@selector(toggleEmoji) keyEquivalent:@""];
    emojiItem.state = emoji ? NSControlStateValueOn : NSControlStateValueOff;
    emojiItem.target = self;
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
    _showingMenu = YES;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, -1) inView:button];
    _showingMenu = NO;
}

- (void)toggleEmoji {
    [self sendCommand:@{@"command": @"emojiToggle"}];
}

- (void)openFocus {
    if (self.showFocus) self.showFocus();
}

- (void)openBackgroundSettings {
    if (self.showSettings) self.showSettings();
}

- (void)startCapture {
    [self sendCommand:@{@"command": @"capture"}];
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

// True while the macOS screenshot tool (Shift-Command-3/4/5) is running. Using it moves the pointer
// off the panel and clicks outside it, which would otherwise close the panel before it is captured.
static BOOL ScreenshotInProgress(void) {
    int bytes = proc_listallpids(NULL, 0);
    if (bytes <= 0) return NO;
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)bytes + 16 * sizeof(pid_t)];
    bytes = proc_listallpids(buffer.mutableBytes, (int)buffer.length);
    if (bytes <= 0) return NO;
    const pid_t *pids = buffer.bytes;
    for (int i = 0; i < bytes / (int)sizeof(pid_t); i++) {
        if (pids[i] <= 0) continue;
        char name[2 * MAXCOMLEN + 1] = {0};
        if (proc_name(pids[i], name, sizeof name) <= 0) continue;
        if (!strcmp(name, "screencaptureui") || !strcmp(name, "screencapture") || !strcmp(name, "Screenshot")) {
            return YES;
        }
    }
    return NO;
}

@interface LoopWindow : NSPanel
@end

@implementation LoopWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender { [NSApp terminate:nil]; }
@end

@interface LoopPanelApp : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property (nonatomic) NSRect anchor;
@property (nonatomic) BOOL focusOnly;   // opened from the clock under the notch: only the Pomodoro window
@property (nonatomic, strong) LoopWindow *window;
@property (nonatomic, strong) LoopPanel *controller;
@property (nonatomic, strong) LoopChannel *channel;
@property (nonatomic, strong, nullable) LoopSettings *settings;
@property (nonatomic, strong, nullable) LoopFocusWindow *focusWindow;
@property (nonatomic, strong, nullable) NSOpenPanel *picker;
@property (nonatomic, strong, nullable) id monitor;
@property (nonatomic, strong, nullable) NSTimer *pointerTimer;
@property (nonatomic) BOOL pointerWasInside;
@end

@implementation LoopPanelApp

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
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

    __weak LoopPanelApp *weakSelf = self;
    self.channel = [[LoopChannel alloc] initWithInput:NSFileHandle.fileHandleWithStandardInput
                                              output:NSFileHandle.fileHandleWithStandardOutput];
    self.controller = [LoopPanel new];
    self.controller.resize = ^(NSSize size) { [weakSelf placeWindow:size]; };
    self.controller.send = ^(NSDictionary *request) { [weakSelf.channel send:request]; };
    self.controller.showPicker = ^{ [weakSelf chooseFile]; };
    self.controller.showSettings = ^{ [weakSelf showBackgroundSettings]; };
    self.controller.showFocus = ^{ [weakSelf showFocusWindow]; };

    [self.channel receive:^(NSDictionary *state) {
        LoopPanelApp *app = weakSelf;
        if (!app) return;
        if (!state || [state[@"close"] boolValue]) {
            [NSApp terminate:nil];
            return;
        }
        if (state[@"focus"]) {
            [app.focusWindow refresh:state[@"focus"]];
            return;
        }
        if (app.focusOnly) return;
        NSArray *widgets = state[@"widgets"];
        NSArray *rules = state[@"rules"];
        if (widgets || rules) {
            [app.settings refresh:widgets rules:rules message:state[@"widgetMessage"]];
            return;
        }
        app.controller.state = state;
        if (!app.window.contentViewController) {
            app.window.contentViewController = app.controller;
            [app.controller refresh];
            app.window.initialFirstResponder = app.controller.table;
            [app presentWindow];
            [app monitorOutsideClicks];
            [app watchPointer];
        } else {
            [app.controller refresh];
        }
    }];
    if (self.focusOnly) [self showFocusWindow];
    else [self.channel send:@{@"ready": @YES}];
}

- (void)presentWindow {
    [self.window orderFrontRegardless];
    [self.window makeKeyWindow];
    self.pointerWasInside = NSPointInRect(NSEvent.mouseLocation, self.window.frame);
}

- (void)watchPointer {
    __weak LoopPanelApp *weakSelf = self;
    // Start closing on mouse exit only after the pointer has actually reached the panel.
    // This leaves enough room to move from the menu bar icon to the list.
    self.pointerTimer = [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer *timer) {
        LoopPanelApp *app = weakSelf;
        if (!app || app.picker || app.controller.showingMenu || app.controller.draggingTrack || !app.window.isVisible) return;

        if (NSPointInRect(NSEvent.mouseLocation, app.window.frame)) {
            app.pointerWasInside = YES;
        } else if (app.pointerWasInside && !ScreenshotInProgress()) {
            [NSApp terminate:nil];
        }
    }];
    self.pointerTimer.tolerance = 0.01;
}

- (void)placeWindow:(NSSize)size {
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSIntersectsRect(candidate.frame, self.anchor)) {
            screen = candidate;
            break;
        }
    }
    NSRect bounds = screen.visibleFrame;
    CGFloat x = MIN(NSMaxX(bounds) - size.width - 4, MAX(NSMinX(bounds) + 4, NSMidX(self.anchor) - size.width / 2));
    CGFloat bottom = NSMinY(bounds) + 4;
    CGFloat top = MIN(NSMaxY(bounds), NSMinY(self.anchor) - 3);
    if (top - bottom < HeaderHeight + RowHeight + 7) top = NSMaxY(bounds);
    size.height = MIN(size.height, top - bottom);
    [self.window setFrame:NSMakeRect(x, top - size.height, size.width, size.height) display:YES];
}

- (void)monitorOutsideClicks {
    __weak LoopPanelApp *weakSelf = self;
    self.monitor = [NSEvent addGlobalMonitorForEventsMatchingMask:
        NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown
        handler:^(NSEvent *event) {
            LoopPanelApp *app = weakSelf;
            if (!app || app.picker || app.controller.showingMenu || app.controller.draggingTrack || !app.window.isVisible) return;
            NSPoint screenPoint = event.locationInWindow;
            if (event.window) {
                NSRect point = NSMakeRect(screenPoint.x, screenPoint.y, 0, 0);
                screenPoint = [event.window convertRectToScreen:point].origin;
            }
            if (!NSPointInRect(screenPoint, app.window.frame) && !NSPointInRect(screenPoint, app.anchor) &&
                !ScreenshotInProgress()) {
                [NSApp terminate:nil];
            }
        }];
}

- (void)showBackgroundSettings {
    __weak LoopChannel *channel = self.channel;
    self.settings = [[LoopSettings alloc] initWithSend:^(NSDictionary *request) {
        [channel send:request];
    }];
    self.settings.window.delegate = self;
    [self.window orderOut:nil];
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];
    [self.settings showWindow:nil];
    [self.channel send:@{@"command": @"backgroundSettings"}];
}

- (void)showFocusWindow {
    __weak LoopChannel *channel = self.channel;
    self.focusWindow = [[LoopFocusWindow alloc] initWithSend:^(NSDictionary *request) {
        [channel send:request];
    }];
    NSWindow *window = self.focusWindow.window;
    window.delegate = self;
    // This helper starts in the background, so macOS may refuse to bring it forward. Without this the window
    // opens behind the app in front.
    window.level = NSFloatingWindowLevel;
    [self.window orderOut:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.focusWindow showWindow:nil];
    [window orderFrontRegardless];
    [self.channel send:@{@"command": @"focusOpen"}];
}

- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == self.settings.window || notification.object == self.focusWindow.window) [NSApp terminate:nil];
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
    self.picker = picker;

    [self.window orderOut:nil];
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];

    __weak LoopPanelApp *weakSelf = self;
    [picker beginWithCompletionHandler:^(NSModalResponse result) {
        LoopPanelApp *app = weakSelf;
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
    if (self.monitor) [NSEvent removeMonitor:self.monitor];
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
        delegate.focusOnly = argc == 3 && strcmp(argv[2], "--focus") == 0;
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
