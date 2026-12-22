#import <AppKit/AppKit.h>

static const CGFloat LoopPillNoteWidth = 25;   // left padding, icon, and gap before the time

static inline NSRect LoopPillNoteRect(NSRect pill) {
    return NSMakeRect(NSMinX(pill), NSMinY(pill), LoopPillNoteWidth, NSHeight(pill));
}

// Today in the calendar and the countdown in the clock.
static inline NSColor *LoopAccentColor(void) {
    return [NSColor colorWithSRGBRed:1 green:0.49 blue:0.11 alpha:1];
}

static inline NSDate *LoopEventDate(id day, id time) {
    if (![day isKindOfClass:NSString.class] || [day length] != 10 ||
        ![time isKindOfClass:NSString.class] || [time length] != 5) return nil;
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        formatter.timeZone = NSTimeZone.localTimeZone;
        formatter.dateFormat = @"yyyy-MM-dd HH:mm";
    });
    NSString *value = [NSString stringWithFormat:@"%@ %@", day, time];
    NSDate *date = [formatter dateFromString:value];
    return date && [[formatter stringFromDate:date] isEqual:value] ? date : nil;
}

static inline NSString *LoopTruncate(NSString *text, NSUInteger limit) {
    if (text.length <= limit) return text;
    return [text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:limit].location];
}
