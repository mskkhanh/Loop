#import "LoopEmoji.h"
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#import "LoopEmojiIndex.h"
#import "LoopEmojiPalette.h"

static NSString *const EnabledKey = @"Emoji.enabled";
static NSString *const RecentKey = @"Emoji.recent";
// Marks the keys Loop types itself, so that the tap lets them through.
static const int64_t OwnEvent = 0x4C4F4F50;
static const NSUInteger MaxResults = 48;
static const NSUInteger MaxQuery = 24;
// Apps with their own ":" picker: Loop stays out of their way.
static NSArray<NSString *> *AppsWithOwnPicker(void) {
    return @[@"com.mskkhanh.note"];   // Note
}

static NSArray<NSString *> *DefaultEmoji(void) {
    return @[@"⭐", @"✅", @"📌", @"✍️", @"✏️", @"😀", @"😄", @"😂",
             @"🥰", @"😍", @"😊", @"😉", @"🤔", @"😎", @"😢", @"0️⃣",
             @"1️⃣", @"2️⃣", @"3️⃣", @"4️⃣", @"5️⃣", @"6️⃣", @"7️⃣", @"8️⃣",
             @"9️⃣", @"🔟", @"📢", @"📣", @"🔥", @"✨", @"🎉", @"🆕",
             @"👉", @"⏰", @"🕐", @"⏳", @"🌟", @"💫", @"👍", @"👏",
             @"🙏", @"👋", @"👌", @"✌️", @"💪", @"🖋️", @"📝", @"✔️"];
}

// The letters of a keyword: letters, digits and the marks that Vietnamese accents are made of.
static BOOL IsKeywordCharacter(unichar c) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet alphanumericCharacterSet];
        [set formUnionWithCharacterSet:NSCharacterSet.nonBaseCharacterSet];
        [set addCharactersInString:@"_-+"];
        allowed = set;
    });
    return [allowed characterIsMember:c];
}

// Characters that input methods send as helpers and that never show: they must not end the keyword.
static BOOL IsInvisible(unichar c) {
    return c == 0x200B || c == 0x200C || c == 0x2060 || c == 0x202F || c == 0xFEFF;
}

static NSString *TypedText(CGEventRef event) {
    UniChar characters[16];
    UniCharCount length = 0;
    CGEventKeyboardGetUnicodeString(event, 16, &length, characters);
    return [NSString stringWithCharacters:characters length:length];
}

static NSUInteger CharacterCount(NSString *text) {
    __block NSUInteger count = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *s, NSRange r, NSRange e, BOOL *stop) { count++; }];
    return count;
}

// A rectangle from the accessibility API (origin at the top left of the main screen) in screen coordinates with the origin at the bottom left.
static NSRect CocoaRect(CGRect rect) {
    CGFloat height = NSScreen.screens.firstObject.frame.size.height;
    return NSMakeRect(rect.origin.x, height - rect.origin.y - rect.size.height, rect.size.width, rect.size.height);
}

@interface LoopEmoji ()
- (CGEventRef)handle:(CGEventRef)event type:(CGEventType)type;
- (void)anchorAttempt:(NSUInteger)attempt session:(NSUInteger)session;
@end

static CGEventRef TapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    return [(__bridge LoopEmoji *)context handle:event type:type];
}

@implementation LoopEmoji {
    NSURL *_indexURL;
    LoopEmojiIndex *_index;
    LoopEmojiPalette *_palette;
    NSUserDefaults *_defaults;
    CFMachPortRef _tap;
    CFRunLoopSourceRef _source;
    NSTimer *_retry;
    BOOL _asked;                          // macOS was asked for the permission during this run
    BOOL _active;                         // a ":" was typed and its keyword is being typed now
    BOOL _anchored;                       // the caret is found and the box may show
    BOOL _previousIsWord;                 // the last typed character is a letter or a digit
    NSMutableString *_keyword;            // what is typed after the ":"
    NSArray<NSString *> *_items;
    NSUInteger _selected;
    NSUInteger _session;
    NSRect _caret;
    NSMutableSet<NSNumber *> *_heldKeys;  // keys whose press was taken: their repeats and their release are taken too
    NSMutableSet<NSNumber *> *_openedApps;
    NSMutableSet<NSNumber *> *_withoutCaret;  // apps that did not give a caret even after the accessibility tree was asked for
}

- (instancetype)initWithIndexURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;
    _indexURL = url;
    _defaults = NSUserDefaults.standardUserDefaults;
    _enabled = [_defaults objectForKey:EnabledKey] ? [_defaults boolForKey:EnabledKey] : YES;
    _keyword = [NSMutableString string];
    _heldKeys = [NSMutableSet set];
    _openedApps = [NSMutableSet set];
    _withoutCaret = [NSMutableSet set];
    _items = @[];
    _palette = [LoopEmojiPalette new];
    __weak LoopEmoji *weakSelf = self;
    _palette.onPick = ^(NSUInteger index) { [weakSelf commit:index]; };
    _palette.onHover = ^(NSUInteger index) { [weakSelf selectItem:index]; };
    return self;
}

- (NSInteger)status {
    if (!_enabled) return 0;
    return _tap ? 1 : 2;
}

- (void)setEnabled:(BOOL)enabled {
    if (_enabled == enabled) return;
    _enabled = enabled;
    [_defaults setBool:enabled forKey:EnabledKey];
    if (enabled) [self start];
    else [self stop];
    if (self.onChange) self.onChange();
}

#pragma mark - Starting and stopping

- (void)start {
    if (!_enabled || _tap) return;
    if (![self createTap]) {
        if (!_asked) {
            _asked = YES;
            AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
            CGRequestListenEventAccess();
        }
        // The permission can be granted while Loop runs, so the tap is tried again until it works.
        if (!_retry) {
            __weak LoopEmoji *weakSelf = self;
            _retry = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { [weakSelf start]; }];
        }
        return;
    }
    [_retry invalidate];
    _retry = nil;
    if (!_index) _index = [[LoopEmojiIndex alloc] initWithURL:_indexURL];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(applicationChanged:)
        name:NSWorkspaceDidActivateApplicationNotification object:nil];
    if (self.onChange) self.onChange();
}

// The tap sits at the last step of the session, after every tap of an input method such as OpenKey. It therefore sees the
// text the input method produced (letters with accents, and the backspaces it sends to change them).
- (BOOL)createTap {
    CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) |
        CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventRightMouseDown) | CGEventMaskBit(kCGEventOtherMouseDown);
    _tap = CGEventTapCreate(kCGAnnotatedSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                            mask, TapCallback, (__bridge void *)self);
    if (!_tap) return NO;
    _source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, _tap, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
    CGEventTapEnable(_tap, true);
    return YES;
}

- (void)stop {
    [_retry invalidate];
    _retry = nil;
    [self deactivate];
    [_heldKeys removeAllObjects];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    if (_tap) {
        CGEventTapEnable(_tap, false);
        CFRunLoopRemoveSource(CFRunLoopGetMain(), _source, kCFRunLoopCommonModes);
        CFRelease(_source);
        CFRelease(_tap);
        _source = NULL;
        _tap = NULL;
    }
}

- (void)dealloc {
    [self stop];
}

- (void)applicationChanged:(NSNotification *)notification {
    [self deactivate];
    _previousIsWord = NO;
}

#pragma mark - Keys

- (CGEventRef)handle:(CGEventRef)event type:(CGEventType)type {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (_tap) CGEventTapEnable(_tap, true);
        [self deactivate];
        return event;
    }
    if (CGEventGetIntegerValueField(event, kCGEventSourceUserData) == OwnEvent) return event;

    if (type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown || type == kCGEventOtherMouseDown) {
        NSPoint point = CGEventGetLocation(event);
        point.y = NSScreen.screens.firstObject.frame.size.height - point.y;
        // A click on the box picks an emoji, so the box must still be there when the click arrives.
        if (_active && [_palette containsPoint:point]) return event;
        [self deactivate];
        _previousIsWord = NO;
        return event;
    }

    NSNumber *code = @(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode));
    if (type == kCGEventKeyUp) {
        if (![_heldKeys containsObject:code]) return event;
        [_heldKeys removeObject:code];
        return NULL;
    }
    if (type != kCGEventKeyDown) return event;
    if ([_heldKeys containsObject:code]) return NULL;

    CGEventFlags flags = CGEventGetFlags(event);
    if (flags & (kCGEventFlagMaskCommand | kCGEventFlagMaskControl)) {
        [self deactivate];
        _previousIsWord = NO;
        return event;
    }
    return _active ? [self keyWhileActive:event code:code.intValue flags:flags] : [self keyWhileIdle:event];
}

// The app the key goes to, which is not the app in front when a panel takes the keys without activating its app.
- (BOOL)hasOwnPicker:(CGEventRef)event {
    pid_t pid = (pid_t)CGEventGetIntegerValueField(event, kCGEventTargetUnixProcessID);
    NSRunningApplication *app = pid > 0 ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid]
                                        : NSWorkspace.sharedWorkspace.frontmostApplication;
    return app.bundleIdentifier && [AppsWithOwnPicker() containsObject:app.bundleIdentifier];
}

- (CGEventRef)keyWhileIdle:(CGEventRef)event {
    NSString *text = TypedText(event);
    if ([text isEqualToString:@":"] && !_previousIsWord && ![self hasOwnPicker:event]) {
        [self activate];
        _previousIsWord = NO;
        return event;
    }
    // Only a ":" that starts a word opens the box, so "Lưu ý:" and "https:" are left alone.
    unichar last = text.length ? [text characterAtIndex:text.length - 1] : 0;
    if (!IsInvisible(last)) _previousIsWord = last != 0 && IsKeywordCharacter(last) && last != '_' && last != '-' && last != '+';
    return event;
}

- (CGEventRef)keyWhileActive:(CGEventRef)event code:(int)code flags:(CGEventFlags)flags {
    BOOL visible = _palette.visible;
    switch (code) {
        case kVK_Escape:
            [self deactivate];
            return visible ? [self take:code] : event;
        case kVK_Return:
        case kVK_ANSI_KeypadEnter:
            if (!visible) {
                [self deactivate];
                return event;
            }
            [self commit:_selected];
            return [self take:code];
        case kVK_Delete:
            if ((flags & kCGEventFlagMaskAlternate) || !_keyword.length) {
                [self deactivate];
                return event;
            }
            [_keyword deleteCharactersInRange:[_keyword rangeOfComposedCharacterSequenceAtIndex:_keyword.length - 1]];
            [self refresh];
            return event;
        case kVK_LeftArrow:
        case kVK_RightArrow:
        case kVK_UpArrow:
        case kVK_DownArrow:
            if (!visible) {
                [self deactivate];
                return event;
            }
            [self moveSelection:code];
            return [self take:code];
        default:
            break;
    }

    NSString *text = TypedText(event);
    BOOL changed = NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (IsInvisible(c)) continue;
        if (!IsKeywordCharacter(c) || _keyword.length >= MaxQuery) {
            // A space, a punctuation mark, Tab or any other key ends the keyword and is typed as usual.
            [self deactivate];
            _previousIsWord = NO;
            return event;
        }
        [_keyword appendFormat:@"%C", c];
        changed = YES;
    }
    if (!text.length) {
        [self deactivate];
        return event;
    }
    if (changed) [self refresh];
    return event;
}

- (CGEventRef)take:(int)code {
    [_heldKeys addObject:@(code)];
    return NULL;
}

#pragma mark - The box

- (void)activate {
    _active = YES;
    _anchored = NO;
    [_keyword setString:@""];
    NSUInteger session = ++_session;
    [self updateItems];
    __weak LoopEmoji *weakSelf = self;
    // The caret is read once the app has put the ":" in its text.
    dispatch_async(dispatch_get_main_queue(), ^{
        LoopEmoji *strongSelf = weakSelf;
        if (strongSelf && strongSelf->_active && strongSelf->_session == session) [strongSelf anchor];
    });
}

- (void)deactivate {
    if (!_active) return;
    _active = NO;
    _anchored = NO;
    _session++;
    [_palette hide];
}

- (void)updateItems {
    _items = _keyword.length ? [_index search:_keyword limit:MaxResults] : [self startingItems];
    _selected = 0;
}

// The emoji used last come first, then the usual ones.
- (NSArray<NSString *> *)startingItems {
    NSMutableArray<NSString *> *items = [NSMutableArray array];
    NSArray *recent = [_defaults arrayForKey:RecentKey] ?: @[];
    for (id emoji in [recent arrayByAddingObjectsFromArray:DefaultEmoji()]) {
        if ([emoji isKindOfClass:NSString.class] && ![items containsObject:emoji] && items.count < MaxResults) [items addObject:emoji];
    }
    return items;
}

- (void)refresh {
    [self updateItems];
    if (_anchored) [_palette showItems:_items selected:_selected];
}

// Finds where the box goes. Chrome and Electron apps give out the caret only after they are asked to build their accessibility
// tree, which takes a moment, so the first time in such an app the caret is looked for a few times before the box shows.
- (void)anchor {
    [self anchorAttempt:0 session:_session];
}

- (void)anchorAttempt:(NSUInteger)attempt session:(NSUInteger)session {
    if (!_active || _session != session) return;
    static const double Delays[] = {0.15, 0.3, 0.6};
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    NSNumber *pid = @(front.processIdentifier);
    NSRect caret;
    if ([self readCaret:&caret application:front.processIdentifier]) {
        [_withoutCaret removeObject:pid];
        [self showAt:caret];
        return;
    }
    BOOL known = [_withoutCaret containsObject:pid];   // this app did not give a caret before: do not make the user wait again
    if (attempt == 0 && front && ![_openedApps containsObject:pid]) {
        [_openedApps addObject:pid];
        AXUIElementRef app = AXUIElementCreateApplication(front.processIdentifier);
        AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
        CFRelease(app);
    }
    if (!known && attempt < sizeof Delays / sizeof Delays[0]) {
        __weak LoopEmoji *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(Delays[attempt] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf anchorAttempt:attempt + 1 session:session];
        });
        return;
    }
    if (pid) [_withoutCaret addObject:pid];
    // No caret: the focused field, when it is a small one (a text box), or else the mouse pointer.
    NSRect field;
    if ([self readFocusedField:&field application:front.processIdentifier] && field.size.height < 90) {
        caret = NSMakeRect(NSMinX(field) + 10, NSMinY(field), 0, NSHeight(field));
    } else {
        NSPoint mouse = NSEvent.mouseLocation;
        caret = NSMakeRect(mouse.x, mouse.y - 10, 0, 20);
    }
    [self showAt:caret];
}

- (void)showAt:(NSRect)caret {
    _caret = caret;
    _anchored = YES;
    [_palette showItems:_items selected:_selected nearCaret:_caret];
}

// The focused element of the app in front (the caller releases it, NULL when there is none). Asking the app itself works in more apps than asking the whole system.
- (AXUIElementRef)newFocusedElement:(pid_t)pid {
    CFTypeRef focused = NULL;
    if (pid > 0) {
        AXUIElementRef app = AXUIElementCreateApplication(pid);
        AXUIElementSetMessagingTimeout(app, 0.15f);
        AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, &focused);
        CFRelease(app);
        if (error == kAXErrorSuccess && focused) return (AXUIElementRef)focused;
    }
    AXUIElementRef system = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(system, 0.15f);
    AXError error = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute, &focused);
    CFRelease(system);
    return error == kAXErrorSuccess && focused ? (AXUIElementRef)focused : NULL;
}

// The frame of the focused element, in screen coordinates with the origin at the bottom left.
- (BOOL)readFocusedField:(NSRect *)frame application:(pid_t)pid {
    AXUIElementRef element = [self newFocusedElement:pid];
    if (!element) return NO;
    BOOL found = NO;
    CFTypeRef position = NULL, size = NULL;
    CGPoint origin = CGPointZero;
    CGSize extent = CGSizeZero;
    if (AXUIElementCopyAttributeValue(element, kAXPositionAttribute, &position) == kAXErrorSuccess && position &&
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute, &size) == kAXErrorSuccess && size &&
        AXValueGetValue((AXValueRef)position, kAXValueTypeCGPoint, &origin) &&
        AXValueGetValue((AXValueRef)size, kAXValueTypeCGSize, &extent) && extent.height > 0) {
        *frame = CocoaRect(CGRectMake(origin.x, origin.y, extent.width, extent.height));
        found = YES;
    }
    if (position) CFRelease(position);
    if (size) CFRelease(size);
    CFRelease(element);
    return found;
}

// The caret of the focused text field, from the accessibility API. Many apps do not give it.
- (BOOL)readCaret:(NSRect *)caret application:(pid_t)pid {
    BOOL found = NO;
    AXUIElementRef element = [self newFocusedElement:pid];
    if (!element) return NO;
    AXUIElementSetMessagingTimeout(element, 0.15f);
    CFTypeRef selection = NULL;
    CFRange range = CFRangeMake(0, 0);
    if (AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute, &selection) == kAXErrorSuccess && selection) {
        if (AXValueGetValue((AXValueRef)selection, kAXValueTypeCFRange, &range)) {
            // The caret itself, then the character before it (the right edge of that is the caret).
            for (int attempt = 0; attempt < 2 && !found; attempt++) {
                if (attempt == 1 && range.location == 0) break;
                CFRange wanted = attempt == 0 ? CFRangeMake(range.location, 0) : CFRangeMake(range.location - 1, 1);
                AXValueRef wantedValue = AXValueCreate(kAXValueTypeCFRange, &wanted);
                CFTypeRef bounds = NULL;
                if (AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute,
                                                               wantedValue, &bounds) == kAXErrorSuccess && bounds) {
                    CGRect rect = CGRectZero;
                    if (AXValueGetValue((AXValueRef)bounds, kAXValueTypeCGRect, &rect) &&
                        rect.size.height > 0 && rect.size.height < 300 && !(rect.origin.x == 0 && rect.origin.y == 0)) {
                        if (attempt == 1) rect.origin.x += rect.size.width;
                        rect.size.width = 0;
                        *caret = CocoaRect(rect);
                        found = YES;
                    }
                    CFRelease(bounds);
                }
                CFRelease(wantedValue);
            }
        }
        CFRelease(selection);
    }
    CFRelease(element);
    return found;
}

- (void)selectItem:(NSUInteger)index {
    if (!_active || index >= _items.count) return;
    _selected = index;
    [_palette setSelected:_selected];
}

- (void)moveSelection:(int)code {
    NSInteger count = (NSInteger)_items.count, columns = (NSInteger)_palette.columns, selected = (NSInteger)_selected;
    if (!count) return;
    if (code == kVK_RightArrow) selected = selected + 1 < count ? selected + 1 : 0;
    else if (code == kVK_LeftArrow) selected = selected > 0 ? selected - 1 : count - 1;
    else if (code == kVK_DownArrow) selected = selected + columns < count ? selected + columns : selected % columns;
    else {
        if (selected - columns >= 0) selected -= columns;
        else {
            NSInteger last = ((count - 1) / columns) * columns + selected;
            selected = last < count ? last : last - columns;
        }
    }
    [self selectItem:(NSUInteger)selected];
}

#pragma mark - Typing the emoji

- (void)commit:(NSUInteger)index {
    if (index >= _items.count) return;
    NSString *emoji = _items[index];
    NSUInteger erase = 1 + CharacterCount(_keyword);   // the ":" and the keyword
    NSMutableArray *recent = [([_defaults arrayForKey:RecentKey] ?: @[]) mutableCopy];
    [recent removeObject:emoji];
    [recent insertObject:emoji atIndex:0];
    if (recent.count > MaxResults) [recent removeObjectsInRange:NSMakeRange(MaxResults, recent.count - MaxResults)];
    [_defaults setObject:recent forKey:RecentKey];
    [self deactivate];
    dispatch_async(dispatch_get_main_queue(), ^{ [self type:emoji erasing:erase]; });
}

// Erases the typed ":keyword" with backspaces and types the emoji. These keys go in at the last step of the session, after the
// input methods, so that an input method does not see them (it would read the emoji as the letter "a").
- (void)type:(NSString *)emoji erasing:(NSUInteger)erase {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (!source) return;
    for (NSUInteger i = 0; i < erase; i++) {
        for (int down = 1; down >= 0; down--) {
            CGEventRef key = CGEventCreateKeyboardEvent(source, kVK_Delete, down == 1);
            CGEventSetIntegerValueField(key, kCGEventSourceUserData, OwnEvent);
            CGEventPost(kCGAnnotatedSessionEventTap, key);
            CFRelease(key);
        }
    }
    NSUInteger length = emoji.length;
    for (NSUInteger start = 0; start < length; start += 16) {
        NSUInteger count = MIN((NSUInteger)16, length - start);
        UniChar characters[16];
        [emoji getCharacters:characters range:NSMakeRange(start, count)];
        for (int down = 1; down >= 0; down--) {
            CGEventRef key = CGEventCreateKeyboardEvent(source, 0, down == 1);
            CGEventKeyboardSetUnicodeString(key, (UniCharCount)count, characters);
            CGEventSetIntegerValueField(key, kCGEventSourceUserData, OwnEvent);
            CGEventPost(kCGAnnotatedSessionEventTap, key);
            CFRelease(key);
        }
    }
    CFRelease(source);
    _previousIsWord = NO;
}

@end
