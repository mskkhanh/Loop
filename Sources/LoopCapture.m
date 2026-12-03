#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LoopCaptureSource.h"

typedef NS_ENUM(NSInteger, CaptureTool) { CaptureArrow, CaptureText, CaptureMosaic };
typedef NS_ENUM(NSInteger, CaptureEdit) { CaptureEditNone, CaptureEditText, CaptureEditTail, CaptureEditTip };

static NSColor *AnnotationOrange(void) {
    return [NSColor colorWithSRGBRed:1 green:0.49 blue:0.11 alpha:1];
}

static NSFont *AnnotationFont(void) {
    return [NSFont systemFontOfSize:21 weight:NSFontWeightRegular];
}

static NSRect DragRect(NSPoint a, NSPoint b) {
    return NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(a.x - b.x), fabs(a.y - b.y));
}

static NSPoint ClampPoint(NSPoint point, NSRect rect) {
    return NSMakePoint(MAX(NSMinX(rect), MIN(point.x, NSMaxX(rect))),
                       MAX(NSMinY(rect), MIN(point.y, NSMaxY(rect))));
}

static NSRect PixelRect(NSRect rect, NSRect frame, NSBitmapImageRep *bitmap) {
    CGFloat x = bitmap.pixelsWide / frame.size.width;
    CGFloat y = bitmap.pixelsHigh / frame.size.height;
    return NSIntersectionRect(NSMakeRect(0, 0, bitmap.pixelsWide, bitmap.pixelsHigh),
        NSIntegralRect(NSMakeRect((rect.origin.x - frame.origin.x) * x,
                                 (rect.origin.y - frame.origin.y) * y,
                                 rect.size.width * x, rect.size.height * y)));
}

static NSBitmapImageRep *Crop(NSBitmapImageRep *source, NSRect pixels) {
    if (NSIsEmptyRect(pixels)) return nil;
    CGImageRef image = CGImageCreateWithImageInRect(source.CGImage, pixels);
    if (!image) return nil;
    NSBitmapImageRep *crop = [[NSBitmapImageRep alloc] initWithCGImage:image];
    CGImageRelease(image);
    return crop;
}

static void Paint(NSBitmapImageRep *image, NSRect frame, NSImageInterpolation interpolation) {
    [image drawInRect:frame fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
        fraction:1 respectFlipped:YES hints:@{NSImageHintInterpolation: @(interpolation)}];
}

static NSBitmapImageRep *Mosaic(NSRect region) {
    if (NSIsEmptyRect(region)) return nil;
    NSInteger width = (NSInteger)ceil(region.size.width / 4);
    NSInteger height = (NSInteger)ceil(region.size.height / 4);
    NSBitmapImageRep *tiles = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:width pixelsHigh:height bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO
        isPlanar:NO colorSpaceName:NSCalibratedWhiteColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!tiles) return nil;

    // Generate opaque tiles independently of the screenshot to remove the original shapes.
    uint8_t *bytes = tiles.bitmapData;
    size_t count = (size_t)tiles.bytesPerRow * height;
    arc4random_buf(bytes, count);
    for (size_t i = 0; i < count; i++) bytes[i] = 49 + bytes[i] / 6;
    return tiles;
}

@interface CaptureMark : NSObject
@property CaptureTool tool;
@property NSPoint start;
@property NSPoint end;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSBitmapImageRep *pixels;
- (CaptureEdit)editAtPoint:(NSPoint)point;
- (void)paint;
@end

@implementation CaptureMark
- (CaptureEdit)editAtPoint:(NSPoint)point {
    if (self.tool == CaptureText) {
        NSSize size = [self.text sizeWithAttributes:@{NSFontAttributeName:AnnotationFont()}];
        NSRect bounds = {self.start, size};
        return NSPointInRect(point, NSInsetRect(bounds, -3, -2)) ? CaptureEditText : CaptureEditNone;
    }
    if (self.tool != CaptureArrow) return CaptureEditNone;
    CGFloat tailDistance = hypot(point.x - self.start.x, point.y - self.start.y);
    CGFloat tipDistance = hypot(point.x - self.end.x, point.y - self.end.y);
    if (MIN(tailDistance, tipDistance) > 9) return CaptureEditNone;
    return tailDistance < tipDistance ? CaptureEditTail : CaptureEditTip;
}

- (void)paint {
    if (self.tool == CaptureText) {
        [self.text drawAtPoint:self.start withAttributes:@{
            NSFontAttributeName: AnnotationFont(),
            NSForegroundColorAttributeName: AnnotationOrange(),
            NSStrokeColorAttributeName: NSColor.blackColor,
            NSStrokeWidthAttributeName: @(-2)
        }];
        return;
    }
    if (self.tool == CaptureMosaic) {
        NSRect rect = DragRect(self.start, self.end);
        if (self.pixels) Paint(self.pixels, rect, NSImageInterpolationNone);
        else {
            [[NSColor colorWithWhite:0 alpha:0.4] setFill];
            NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
            [NSColor.whiteColor setStroke];
            [NSBezierPath strokeRect:rect];
        }
        return;
    }
    CGFloat dx = self.end.x - self.start.x, dy = self.end.y - self.start.y;
    CGFloat distance = hypot(dx, dy);
    if (distance < 2) return;
    CGFloat length = MIN(15, distance * 0.45), spread = length * 0.52;
    CGFloat x = dx / distance, y = dy / distance;
    NSPoint base = NSMakePoint(self.end.x - length * x, self.end.y - length * y);
    NSBezierPath *shaft = [NSBezierPath bezierPath];
    shaft.lineWidth = 4;
    shaft.lineCapStyle = NSLineCapStyleRound;
    [shaft moveToPoint:self.start];
    [shaft lineToPoint:base];
    [AnnotationOrange() set];
    [shaft stroke];
    NSBezierPath *tip = [NSBezierPath bezierPath];
    [tip moveToPoint:self.end];
    [tip lineToPoint:NSMakePoint(base.x - y * spread, base.y + x * spread)];
    [tip lineToPoint:NSMakePoint(base.x + y * spread, base.y - x * spread)];
    [tip closePath];
    [tip fill];
}
@end

@class CaptureCanvas;
@interface CapturePanel : NSPanel
@property (nonatomic, weak) CaptureCanvas *canvas;
@end

@interface CaptureCanvas : NSView <NSTextFieldDelegate>
@property (nonatomic, strong) NSBitmapImageRep *screenImage;
@property (nonatomic, strong) NSBitmapImageRep *image;
@property (nonatomic, copy) NSArray<NSDictionary *> *windows;
@property NSRect displayBounds;
@property NSRect selection;
@property NSRect hover;
@property NSPoint down;
@property BOOL selecting;
@property BOOL preparingWindow;
@property CaptureTool tool;
@property (nonatomic, strong) NSMutableArray<CaptureMark *> *marks;
@property (nonatomic, strong) CaptureMark *draft;
@property (nonatomic, strong) CaptureMark *selectedMark;
@property CaptureEdit editing;
@property NSPoint originalStart;
@property NSPoint originalEnd;
@property (nonatomic, strong) NSUndoManager *annotationHistory;
@property (nonatomic, strong) NSBox *toolbar;
@property (nonatomic, strong) NSTextField *field;
@property (nonatomic, copy) void (^didSelect)(CaptureCanvas *, CGWindowID);
- (void)useWindowImage:(NSBitmapImageRep *)image;
- (void)chooseTool:(CaptureTool)tool;
- (void)undoAnnotation;
- (void)exportToDownloads:(BOOL)save;
@end

@implementation CapturePanel
- (BOOL)canBecomeKeyWindow { return YES; }

- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown) {
        if (event.keyCode == 53) { [NSApp terminate:nil]; return; }
        if (event.keyCode == 36 || event.keyCode == 76) {
            [self.canvas exportToDownloads:(event.modifierFlags & NSEventModifierFlagCommand) != 0];
            return;
        }
        NSString *characters = event.charactersIgnoringModifiers.lowercaseString;
        NSEventModifierFlags modifiers = event.modifierFlags & (NSEventModifierFlagCommand |
            NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
        if (modifiers == NSEventModifierFlagCommand) {
            if ([characters isEqualToString:@"c"] || [characters isEqualToString:@"s"]) {
                [self.canvas exportToDownloads:[characters isEqualToString:@"s"]];
                return;
            }
            if ([characters isEqualToString:@"z"]) {
                [self.canvas undoAnnotation];
                return;
            }
        }
        if (!self.canvas.field && self.canvas.toolbar && !modifiers) {
            unichar key = characters.length == 1 ? [characters characterAtIndex:0] : 0;
            if (key >= '1' && key <= '3') {
                [self.canvas chooseTool:(CaptureTool)(key - '1')];
                return;
            }
        }
    }
    [super sendEvent:event];
}
@end

@implementation CaptureCanvas
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways |
                NSTrackingInVisibleRect owner:self userInfo:nil]];
}

- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor]; }

- (NSPoint)pointForEvent:(NSEvent *)event {
    return [self convertPoint:event.locationInWindow fromView:nil];
}

- (NSDictionary *)windowAtPoint:(NSPoint)point {
    NSPoint global = NSMakePoint(self.displayBounds.origin.x + point.x,
                                 self.displayBounds.origin.y + point.y);
    for (NSDictionary *window in self.windows) {
        if ([window[(id)kCGWindowLayer] integerValue] != 0 ||
            [window[(id)kCGWindowOwnerPID] intValue] == NSProcessInfo.processInfo.processIdentifier ||
            [window[(id)kCGWindowAlpha] doubleValue] <= 0.01) continue;
        CGRect rect;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)window[(id)kCGWindowBounds],
             &rect) || rect.size.width < 12 || rect.size.height < 12) continue;
        if (CGRectContainsPoint(rect, global)) return window;
    }
    return nil;
}

- (NSRect)rectForWindow:(NSDictionary *)window {
    CGRect rect;
    if (!window || !CGRectMakeWithDictionaryRepresentation(
        (__bridge CFDictionaryRef)window[(id)kCGWindowBounds], &rect)) return NSZeroRect;
    return NSIntersectionRect(self.bounds, NSOffsetRect(rect, -self.displayBounds.origin.x,
                                                        -self.displayBounds.origin.y));
}

- (void)mouseMoved:(NSEvent *)event {
    if (self.image || self.selecting) return;
    self.hover = [self rectForWindow:[self windowAtPoint:[self pointForEvent:event]]];
    self.needsDisplay = YES;
}

- (void)mouseEntered:(NSEvent *)event { [self mouseMoved:event]; }

- (void)mouseExited:(NSEvent *)event {
    if (self.image || self.selecting) return;
    self.hover = NSZeroRect;
    self.needsDisplay = YES;
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self pointForEvent:event];
    if (!self.image) {
        self.down = point;
        self.selecting = YES;
        self.hover = NSMakeRect(point.x, point.y, 0, 0);
        self.needsDisplay = YES;
        return;
    }
    if (self.preparingWindow) return;
    [self commitText];
    self.selectedMark = nil;
    self.needsDisplay = YES;
    if (!NSPointInRect(point, self.selection)) return;
    for (CaptureMark *mark in self.marks.reverseObjectEnumerator) {
        CaptureEdit edit = [mark editAtPoint:point];
        if (edit == CaptureEditNone) continue;
        self.selectedMark = mark;
        self.editing = edit;
        self.originalStart = mark.start;
        self.originalEnd = mark.end;
        self.down = point;
        return;
    }
    if (self.tool == CaptureText) {
        [self startTextAtPoint:point];
        return;
    }
    self.draft = [CaptureMark new];
    self.draft.tool = self.tool;
    self.draft.start = point;
    self.draft.end = point;
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint point = [self pointForEvent:event];
    if (self.selecting) {
        self.hover = DragRect(self.down, ClampPoint(point, self.bounds));
    } else if (self.editing != CaptureEditNone) {
        BOOL tip = self.editing == CaptureEditTip;
        NSPoint origin = tip ? self.originalEnd : self.originalStart;
        NSPoint position = NSMakePoint(origin.x + point.x - self.down.x, origin.y + point.y - self.down.y);
        position = ClampPoint(position, self.selection);
        if (tip) self.selectedMark.end = position;
        else self.selectedMark.start = position;
    }
    if (self.draft) self.draft.end = ClampPoint(point, self.selection);
    self.needsDisplay = YES;
}

- (void)mouseUp:(NSEvent *)event {
    if (self.selecting) {
        self.selecting = NO;
        NSPoint point = [self pointForEvent:event];
        NSDictionary *window = hypot(point.x - self.down.x, point.y - self.down.y) <= 4 ?
            [self windowAtPoint:point] : nil;
        NSRect rect = window ? [self rectForWindow:window] :
            NSIntersectionRect(self.bounds, DragRect(self.down, point));
        if (rect.size.width < 2 || rect.size.height < 2) {
            [self mouseMoved:event];
            return;
        }
        self.image = Crop(self.screenImage, PixelRect(rect, self.bounds, self.screenImage));
        if (!self.image) return;
        self.selection = rect;
        self.marks = [NSMutableArray array];
        self.preparingWindow = window != nil;
        self.didSelect(self, [window[(id)kCGWindowNumber] unsignedIntValue]);
        if (!self.preparingWindow) [self showToolbar];
    } else if (self.editing != CaptureEditNone) {
        [self mouseDragged:event];
        CaptureMark *mark = self.selectedMark;
        NSPoint start = self.originalStart, end = self.originalEnd;
        self.editing = CaptureEditNone;
        if (!NSEqualPoints(mark.start, start) || !NSEqualPoints(mark.end, end)) {
            [self recordUndo:^(CaptureCanvas *canvas) {
                mark.start = start;
                mark.end = end;
                canvas.selectedMark = mark;
            }];
        }
    } else if (self.draft) {
        [self mouseDragged:event];
        CaptureMark *mark = self.draft;
        self.draft = nil;
        if (mark.tool == CaptureMosaic) {
            NSRect rect = DragRect(mark.start, mark.end);
            mark.pixels = Mosaic(rect);
            if (mark.pixels) [self addAnnotation:mark];
        } else if (hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y) > 2) {
            [self addAnnotation:mark];
        }
    }
    self.needsDisplay = YES;
}

- (void)useWindowImage:(NSBitmapImageRep *)image {
    if (image) {
        // Fit a full cross-display window into the editor on the display that selected it.
        CGFloat ratio = (CGFloat)image.pixelsWide / image.pixelsHigh;
        NSSize size = self.selection.size;
        if (size.width / size.height > ratio) size.width = size.height * ratio;
        else size.height = size.width / ratio;
        self.selection = NSMakeRect(self.selection.origin.x, self.selection.origin.y, size.width, size.height);
        self.image = image;
    }
    self.preparingWindow = NO;
    [self showToolbar];
    self.needsDisplay = YES;
}

- (void)startTextAtPoint:(NSPoint)point {
    CGFloat width = MAX(28, MIN(250, NSMaxX(self.bounds) - point.x));
    self.field = [[NSTextField alloc] initWithFrame:NSMakeRect(point.x, point.y, width, 30)];
    self.field.font = AnnotationFont();
    self.field.textColor = AnnotationOrange();
    self.field.placeholderString = @"Nhập chữ";
    self.field.accessibilityLabel = @"Chữ trên ảnh";
    self.field.delegate = self;
    [self addSubview:self.field];
    [self.window makeFirstResponder:self.field];
    [(NSTextView *)self.field.currentEditor setAllowsUndo:YES];
}

- (void)commitText {
    if (!self.field) return;
    [self.window makeFirstResponder:self];
    NSString *value = [self.field.stringValue stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (value.length) {
        CaptureMark *mark = [CaptureMark new];
        mark.tool = CaptureText;
        mark.text = value;
        mark.start = self.field.frame.origin;
        [self addAnnotation:mark];
    }
    [self.field removeFromSuperview];
    self.field = nil;
    self.needsDisplay = YES;
}

- (void)addAnnotation:(CaptureMark *)mark {
    [self.marks addObject:mark];
    self.selectedMark = mark;
    [self recordUndo:^(CaptureCanvas *canvas) {
        [canvas.marks removeObjectIdenticalTo:mark];
        if (canvas.selectedMark == mark) canvas.selectedMark = nil;
    }];
}

- (void)recordUndo:(void (^)(CaptureCanvas *))action {
    if (!self.annotationHistory) {
        self.annotationHistory = [NSUndoManager new];
        self.annotationHistory.groupsByEvent = NO;
    }
    [self.annotationHistory beginUndoGrouping];
    [self.annotationHistory registerUndoWithTarget:self handler:action];
    [self.annotationHistory endUndoGrouping];
}

- (void)undoAnnotation {
    if (self.draft || self.editing != CaptureEditNone) return;
    NSUndoManager *undo = self.field ? self.field.currentEditor.undoManager : self.annotationHistory;
    if (undo.canUndo) {
        [undo undo];
        self.needsDisplay = YES;
    }
}

- (void)chooseTool:(CaptureTool)tool {
    [self commitText];
    self.tool = tool;
    for (NSButton *button in ((NSStackView *)self.toolbar.contentView).arrangedSubviews) {
        if (button.tag >= 0) button.state = button.tag == tool ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

- (void)toolbarAction:(NSButton *)button {
    if (button.tag >= 0) [self chooseTool:button.tag];
    else [self exportToDownloads:button.tag == -2];
}

- (void)showToolbar {
    if (self.toolbar) return;
    NSArray *symbols = @[@"arrow.up.right", @"", @"square.grid.3x3.fill", @"doc.on.doc", @"arrow.down.to.line"];
    NSArray *labels = @[@"Mũi tên (1)", @"Chèn chữ (2)", @"Mosaic (3)",
        @"Sao chép (Enter hoặc ⌘C)", @"Lưu vào Downloads (⌘ Enter hoặc ⌘S)"];
    NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)symbols.count; i++) {
        NSImage *icon = i == CaptureText ? nil :
            [NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil];
        NSButton *button = icon ? [NSButton buttonWithImage:icon target:self action:@selector(toolbarAction:)] :
            [NSButton buttonWithTitle:@"A" target:self action:@selector(toolbarAction:)];
        button.bezelStyle = NSBezelStyleAccessoryBarAction;
        button.tag = i < 3 ? i : 2 - i;
        if (i < 3) [button setButtonType:NSButtonTypeOnOff];
        button.contentTintColor = i == CaptureArrow ? AnnotationOrange() : NSColor.whiteColor;
        button.toolTip = labels[i];
        button.accessibilityLabel = labels[i];
        [button.widthAnchor constraintEqualToConstant:28].active = YES;
        [button.heightAnchor constraintEqualToConstant:26].active = YES;
        [buttons addObject:button];
    }
    NSStackView *stack = [NSStackView stackViewWithViews:buttons];
    stack.spacing = 3;
    stack.edgeInsets = NSEdgeInsetsMake(4, 5, 4, 5);
    CGFloat width = 162, height = 34;
    CGFloat x = MAX(5, MIN(NSMaxX(self.selection) - width, NSMaxX(self.bounds) - width - 5));
    CGFloat y = NSMaxY(self.selection) + 7;
    if (y + height > NSMaxY(self.bounds)) y = MAX(5, NSMinY(self.selection) - height - 7);
    self.toolbar = [[NSBox alloc] initWithFrame:NSMakeRect(x, y, width, height)];
    self.toolbar.boxType = NSBoxCustom;
    self.toolbar.titlePosition = NSNoTitle;
    self.toolbar.cornerRadius = 8;
    self.toolbar.borderWidth = 1;
    self.toolbar.borderColor = [NSColor colorWithWhite:0.3 alpha:1];
    self.toolbar.fillColor = [NSColor colorWithWhite:0.06 alpha:1];
    self.toolbar.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.toolbar.contentViewMargins = NSZeroSize;
    self.toolbar.contentView = stack;
    [self addSubview:self.toolbar];
    [self chooseTool:CaptureArrow];
    [self.window makeFirstResponder:self];
}

- (void)paintSelection {
    [NSGraphicsContext saveGraphicsState];
    [NSBezierPath clipRect:self.selection];
    Paint(self.image, self.selection, NSImageInterpolationHigh);
    for (CaptureMark *mark in self.marks) [mark paint];
    [self.draft paint];
    [NSGraphicsContext restoreGraphicsState];
}

- (NSString *)dimensionsForRect:(NSRect)rect {
    if (self.image) {
        return [NSString stringWithFormat:@"%ld × %ld px", self.image.pixelsWide, self.image.pixelsHigh];
    }
    NSSize size = PixelRect(rect, self.bounds, self.screenImage).size;
    if (NSIsEmptyRect(rect)) {
        size.width = round(rect.size.width * self.screenImage.pixelsWide / self.bounds.size.width);
        size.height = round(rect.size.height * self.screenImage.pixelsHigh / self.bounds.size.height);
    }
    return [NSString stringWithFormat:@"%.0f × %.0f px", size.width, size.height];
}

- (void)paintDimensionsForRect:(NSRect)rect {
    NSString *text = [self dimensionsForRect:rect];
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:10
        weight:NSFontWeightMedium], NSForegroundColorAttributeName:AnnotationOrange()};
    NSSize size = [text sizeWithAttributes:attributes];
    CGFloat width = size.width + 10, height = size.height + 4;
    CGFloat x = MAX(3, MIN(NSMinX(rect), NSMaxX(self.bounds) - width - 3));
    CGFloat y = NSMinY(rect) - height - 4;
    if (y < 3) y = NSMinY(rect) + 4;
    y = MAX(3, MIN(y, NSMaxY(self.bounds) - height - 3));
    NSRect badge = NSMakeRect(x, y, width, height);
    [[NSColor colorWithWhite:0.08 alpha:0.96] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:badge xRadius:4 yRadius:4] fill];
    [text drawAtPoint:NSMakePoint(x + 5, y + 2) withAttributes:attributes];
}

- (void)paintArrowHandles {
    CaptureMark *mark = self.selectedMark;
    if (!mark || mark.tool != CaptureArrow) return;
    [NSGraphicsContext saveGraphicsState];
    [NSBezierPath clipRect:self.selection];
    NSPoint points[] = {mark.start, mark.end};
    for (NSUInteger index = 0; index < 2; index++) {
        NSPoint point = points[index];
        NSBezierPath *handle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(point.x - 4, point.y - 4, 8, 8)];
        [NSColor.blackColor setFill];
        [handle fill];
        [AnnotationOrange() setStroke];
        [handle stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawRect:(NSRect)dirtyRect {
    Paint(self.screenImage, self.bounds, NSImageInterpolationHigh);
    [[NSColor colorWithWhite:0 alpha:0.47] setFill];
    NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);

    NSRect rect = self.image ? self.selection : self.hover;
    if (!NSIsEmptyRect(rect)) {
        if (self.image) {
            [self paintSelection];
            [self paintArrowHandles];
        }
        else {
            [NSGraphicsContext saveGraphicsState];
            [NSBezierPath clipRect:rect];
            Paint(self.screenImage, self.bounds, NSImageInterpolationHigh);
            [NSGraphicsContext restoreGraphicsState];
        }
        CGFloat line = 1 / MAX(1, self.window.backingScaleFactor);
        NSRect aligned = [self backingAlignedRect:rect options:NSAlignAllEdgesNearest];
        NSBezierPath *border = [NSBezierPath bezierPathWithRect:NSInsetRect(aligned, line / 2, line / 2)];
        border.lineWidth = line;
        [[NSColor colorWithSRGBRed:0.25 green:0.9 blue:0.43 alpha:1] setStroke];
        [border stroke];
    }
    if (self.selecting || !NSIsEmptyRect(rect)) [self paintDimensionsForRect:rect];
}

- (NSData *)renderPNG {
    NSInteger width = self.image.pixelsWide, height = self.image.pixelsHigh;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
        (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, width / self.selection.size.width, -height / self.selection.size.height);
    CGContextTranslateCTM(context, -NSMinX(self.selection), -NSMinY(self.selection));
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:YES];
    [self paintSelection];
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef output = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!output) return nil;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:output];
    CGImageRelease(output);
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

- (void)exportToDownloads:(BOOL)save {
    if (!self.image || self.preparingWindow) return;
    [self commitText];
    NSData *png = [self renderPNG];
    if (png) {
        if (save) {
            NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory
                inDomains:NSUserDomainMask].firstObject;
            NSDateFormatter *formatter = [NSDateFormatter new];
            formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
            formatter.dateFormat = @"yyyy-MM-dd_HH-mm-ss-SSS";
            NSString *name = [NSString stringWithFormat:@"Loop_%@.png", [formatter stringFromDate:NSDate.date]];
            NSError *error = nil;
            if (directory && [png writeToURL:[directory URLByAppendingPathComponent:name]
                options:NSDataWritingWithoutOverwriting error:&error]) { [NSApp terminate:nil]; return; }
        } else {
            NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
            [pasteboard clearContents];
            if ([pasteboard setData:png forType:NSPasteboardTypePNG]) { [NSApp terminate:nil]; return; }
        }
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = save ? @"Không lưu được ảnh vào Downloads" : @"Không sao chép được ảnh";
    [alert beginSheetModalForWindow:self.window completionHandler:nil];
}
@end

@interface CaptureApp : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) LoopCaptureSource *source;
@property (nonatomic, strong) NSMutableArray<CapturePanel *> *panels;
@end

@implementation CaptureApp
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    if (!CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess()) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Cho phép Loop chụp màn hình";
        alert.informativeText = @"Trong Quyền riêng tư & Bảo mật, bật quyền ghi màn hình cho Loop hoặc Loop Capture, rồi mở lại chế độ chụp.";
        [alert addButtonWithTitle:@"Mở Cài đặt"];
        [alert addButtonWithTitle:@"Đóng"];
        [self activate];
        if ([alert runModal] == NSAlertFirstButtonReturn) {
            [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
                @"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
        }
        [NSApp terminate:nil];
        return;
    }
    self.source = [LoopCaptureSource new];
    NSArray<NSScreen *> *screens = NSScreen.screens;
    [self.source captureDisplays:screens reply:^(NSDictionary *images) {
        [self showScreens:screens withImages:images];
    }];
}

- (void)activate {
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];
}

- (void)showScreens:(NSArray<NSScreen *> *)screens withImages:(NSDictionary *)images {
    self.panels = [NSMutableArray array];
    CapturePanel *key = nil;
    for (NSScreen *screen in screens) {
        NSNumber *identifier = screen.deviceDescription[@"NSScreenNumber"];
        NSBitmapImageRep *image = images[identifier];
        if (!image) continue;
        CapturePanel *panel = [[CapturePanel alloc] initWithContentRect:screen.frame
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO screen:screen];
        [panel setFrame:screen.frame display:NO];
        panel.title = @"Chụp màn hình – Loop";
        panel.level = NSScreenSaverWindowLevel;
        panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
            NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
        panel.hidesOnDeactivate = NO;
        panel.acceptsMouseMovedEvents = YES;
        CaptureCanvas *canvas = [[CaptureCanvas alloc] initWithFrame:(NSRect){NSZeroPoint, screen.frame.size}];
        canvas.screenImage = image;
        canvas.windows = self.source.windows;
        canvas.displayBounds = CGDisplayBounds(identifier.unsignedIntValue);
        __weak CaptureApp *weakSelf = self;
        canvas.didSelect = ^(CaptureCanvas *selection, CGWindowID window) {
            [weakSelf selected:selection window:window];
        };
        panel.canvas = canvas;
        panel.contentView = canvas;
        panel.initialFirstResponder = canvas;
        [self.panels addObject:panel];
        if (NSPointInRect(NSEvent.mouseLocation, screen.frame)) key = panel;
        [panel orderFrontRegardless];
    }
    if (self.panels.count == 0) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Loop chưa chụp được màn hình";
        alert.informativeText = @"Hãy kiểm tra quyền ghi màn hình, rồi thử lại.";
        [self activate];
        [alert runModal];
        [NSApp terminate:nil];
        return;
    }
    [self activate];
    [(key ?: self.panels.firstObject) makeKeyWindow];
}

- (void)selected:(CaptureCanvas *)selection window:(CGWindowID)identifier {
    NSArray *panels = self.panels.copy;
    for (CapturePanel *panel in panels) {
        if (panel.canvas == selection) continue;
        [panel orderOut:nil];
        [self.panels removeObject:panel];
    }
    [selection.window makeKeyWindow];
    if (identifier) [self.source captureWindow:identifier reply:^(NSBitmapImageRep *image) {
        [selection useWindowImage:image];
    }];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        __attribute__((objc_precise_lifetime)) CaptureApp *delegate = [CaptureApp new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
