#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LoopPlayback.h"

static const CGFloat PanelWidth = 318;
static const CGFloat RowHeight = 32;
static const CGFloat HeaderHeight = 44;
static const NSInteger VisibleRows = 8;

static NSImage *Icon(NSString *name) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *configuration =
        [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium];
    return [image imageWithSymbolConfiguration:configuration];
}

static NSButton *IconButton(NSString *symbol, NSString *label, id target, SEL action) {
    NSButton *button = [NSButton buttonWithImage:Icon(symbol) target:target action:action];
    button.bordered = NO;
    button.contentTintColor = NSColor.secondaryLabelColor;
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
@end

@implementation TrackTable
- (void)keyDown:(NSEvent *)event {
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
    [NSColor.quaternaryLabelColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:highlight xRadius:6 yRadius:6] fill];
}
@end

@interface TrackCell : NSTableCellView
@property (nonatomic, strong) NSImageView *indicator;
@property (nonatomic, strong) NSButton *removeButton;
@property (nonatomic, weak) LoopTrack *track;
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
@end

@interface LoopPanel : NSViewController <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, strong) LoopPlayback *playback;
@property (nonatomic, weak) NSPopover *popover;
@property (nonatomic, weak) NSStatusBarButton *anchor;
@property (nonatomic, strong) NSTableView *table;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) NSTextField *emptyLabel;
@property (nonatomic, strong) NSTextField *messageLabel;
@property (nonatomic, strong) NSLayoutConstraint *messageHeight;
@property (nonatomic, strong) NSButton *playButton;
@property (nonatomic, strong) NSButton *modeButton;
@property (nonatomic, copy) NSArray<LoopTrack *> *tracks;
- (void)refresh;
@end

@implementation LoopPanel

- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, 220)];
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.playButton = IconButton(@"play.fill", @"Phát", self, @selector(togglePlayback));

    self.modeButton = [NSButton buttonWithTitle:@"" image:Icon(@"repeat")
                                         target:self action:@selector(chooseMode:)];
    self.modeButton.bordered = NO;
    self.modeButton.imagePosition = NSImageLeading;
    self.modeButton.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.modeButton.contentTintColor = NSColor.secondaryLabelColor;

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
    if (!self.isViewLoaded) return;
    self.tracks = self.playback.tracks;
    self.table.allowsEmptySelection = YES;
    [self.table reloadData];
    self.emptyLabel.hidden = self.tracks.count != 0;
    self.scroll.hidden = self.tracks.count == 0;
    self.playButton.enabled = self.tracks.count != 0;
    self.playButton.image = Icon(self.playback.isPlaying ? @"pause.fill" : @"play.fill");
    self.playButton.accessibilityLabel = self.playback.isPlaying ? @"Tạm dừng" : @"Phát";
    self.playButton.toolTip = self.playButton.accessibilityLabel;

    LoopRepeatMode mode = self.playback.repeatMode;
    self.modeButton.title = ModeTitle(mode);
    self.modeButton.image = Icon(ModeSymbol(mode));
    self.modeButton.accessibilityLabel = [@"Chế độ phát, " stringByAppendingString:ModeTitle(mode)];
    self.modeButton.toolTip = @"Chọn chế độ phát";

    NSString *message = self.playback.message;
    self.messageLabel.stringValue = message ?: @"";
    self.messageLabel.hidden = message == nil;
    self.messageHeight.constant = message ? 28 : 0;
    CGFloat rowsHeight = self.tracks.count ? MIN(self.tracks.count, VisibleRows) * RowHeight : 50;
    self.popover.contentSize = NSMakeSize(PanelWidth, HeaderHeight + rowsHeight + self.messageHeight.constant + 7);
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return self.tracks.count;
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

    LoopTrack *track = self.tracks[row];
    BOOL current = track == self.playback.currentTrack;
    BOOL playing = current && self.playback.isPlaying;
    NSString *symbol = self.playback.repeatMode == LoopRepeatOff ? @"play.fill" : ModeSymbol(self.playback.repeatMode);
    cell.track = track;
    cell.textField.stringValue = track.title;
    cell.textField.toolTip = track.title;
    cell.textField.font = [NSFont systemFontOfSize:13 weight:current ? NSFontWeightSemibold : NSFontWeightRegular];
    cell.indicator.image = current ? Icon(playing ? symbol : @"pause.fill") : nil;
    cell.indicator.contentTintColor = playing ? NSColor.controlAccentColor : NSColor.secondaryLabelColor;
    cell.indicator.accessibilityLabel = current ? (playing ? @"Đang phát" : @"Đang tạm dừng") : nil;
    cell.removeButton.accessibilityLabel = [@"Xóa " stringByAppendingString:track.title];
    return cell;
}

- (void)activateTableRow:(NSTableView *)table {
    NSInteger row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow;
    if (row >= 0 && row < (NSInteger)self.tracks.count) {
        [self.playback activateTrack:self.tracks[row]];
    }
}

- (void)removeTrack:(NSButton *)sender {
    TrackCell *cell = (TrackCell *)sender.superview;
    if (cell.track) [self.playback removeTrack:cell.track];
}

- (void)togglePlayback {
    [self.playback togglePlayback];
}

- (void)chooseMode:(NSButton *)sender {
    NSMenu *menu = [NSMenu new];
    for (LoopRepeatMode mode = LoopRepeatOff; mode <= LoopRepeatTrack; mode++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:ModeTitle(mode)
                                                     action:@selector(setMode:) keyEquivalent:@""];
        item.target = self;
        item.tag = mode;
        item.state = self.playback.repeatMode == mode ? NSControlStateValueOn : NSControlStateValueOff;
        item.image = Icon(ModeSymbol(mode));
        [menu addItem:item];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, -1) inView:sender];
}

- (void)setMode:(NSMenuItem *)sender {
    self.playback.repeatMode = (LoopRepeatMode)sender.tag;
}

- (void)showOptions:(NSButton *)sender {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *restore = [menu addItemWithTitle:@"Khôi phục âm nền có sẵn"
                                         action:@selector(restoreSounds) keyEquivalent:@""];
    restore.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit = [menu addItemWithTitle:@"Thoát Loop" action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, -1) inView:sender];
}

- (void)restoreSounds {
    [self.playback restoreSounds];
}

- (void)addTrack {
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.title = @"Thêm nhạc";
    picker.prompt = @"Thêm";
    picker.allowedContentTypes = @[UTTypeAudio];
    picker.canChooseDirectories = NO;
    picker.canChooseFiles = YES;
    picker.allowsMultipleSelection = NO;

    [self.popover close];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    [picker beginWithCompletionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && picker.URL) {
            [self.playback addAudioAtURL:picker.URL];
        }
        NSStatusBarButton *anchor = self.anchor;
        if (anchor.window && !self.popover.shown) {
            [self.popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
        }
    }];
}

@end

@interface LoopApp : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) LoopPlayback *playback;
@end

@implementation LoopApp
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.playback = [[LoopPlayback alloc] initWithDefaults:NSUserDefaults.standardUserDefaults
                                                   bundle:NSBundle.mainBundle];
    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    button.image = Icon(@"music.note");
    button.image.template = YES;
    button.accessibilityLabel = @"Loop";
    button.toolTip = @"Loop";
    button.target = self;
    button.action = @selector(togglePanel:);
}

- (void)togglePanel:(NSStatusBarButton *)sender {
    if (self.popover.shown) {
        [self.popover close];
        return;
    }
    if (!self.popover) {
        self.popover = [NSPopover new];
        self.popover.behavior = NSPopoverBehaviorTransient;
        self.popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

        LoopPanel *panel = [LoopPanel new];
        panel.playback = self.playback;
        panel.popover = self.popover;
        panel.anchor = sender;
        self.popover.contentViewController = panel;

        __weak LoopPanel *weakPanel = panel;
        self.playback.onChange = ^{ [weakPanel refresh]; };
    }
    [self.popover showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMinY];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        LoopApp *delegate = [LoopApp new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
