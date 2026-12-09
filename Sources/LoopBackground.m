#import "LoopBackground.h"
#import <libproc.h>
#import <signal.h>
#import <sys/proc_info.h>
#import <unistd.h>

typedef NS_ENUM(NSInteger, WidgetElection) {
    WidgetUnavailable, WidgetDefault, WidgetAllowed, WidgetBlocked
};

// Each widget is one switch. Its parts are the PlugInKit extensions (bundle id and executable) that belong to it.
static NSDictionary *Part(NSString *bundle, NSString *path) { return @{@"bundle": bundle, @"path": path}; }

static NSArray<NSDictionary *> *SupportedWidgets(void) {
    NSString *apps = @"/System/Applications/";
    NSString *core = @"/System/Library/CoreServices/";
    return @[
        @{@"id": @"reminders", @"parts": @[
            Part(@"com.apple.reminders.WidgetExtension",
                 [apps stringByAppendingString:@"Reminders.app/Contents/PlugIns/RemindersWidgetExtension.appex/Contents/MacOS/RemindersWidgetExtension"])]},
        @{@"id": @"notes", @"parts": @[
            Part(@"com.apple.Notes.WidgetExtension",
                 [apps stringByAppendingString:@"Notes.app/Contents/PlugIns/com.apple.Notes.WidgetExtension.appex/Contents/MacOS/com.apple.Notes.WidgetExtension"])]},
        @{@"id": @"journal", @"parts": @[
            Part(@"com.apple.journal.widgets.secure",
                 [apps stringByAppendingString:@"Journal.app/Contents/PlugIns/JournalWidgetsSecure.appex/Contents/MacOS/JournalWidgetsSecure"]),
            Part(@"com.apple.journal.widgets",
                 [apps stringByAppendingString:@"Journal.app/Contents/PlugIns/JournalWidgets.appex/Contents/MacOS/JournalWidgets"])]},
        @{@"id": @"stocks", @"parts": @[
            Part(@"com.apple.stocks.widget",
                 [apps stringByAppendingString:@"Stocks.app/Contents/PlugIns/StocksWidget.appex/Contents/MacOS/StocksWidget"])]},
        @{@"id": @"screenTime", @"parts": @[
            Part(@"com.apple.ScreenTimeWidgetApplication.ScreenTimeWidgetExtension",
                 [core stringByAppendingString:@"Screen Time.app/Contents/PlugIns/ScreenTimeWidgetExtension.appex/Contents/MacOS/ScreenTimeWidgetExtension"]),
            Part(@"com.apple.ScreenTimeWidgetApplication.ScreenTimeWidgetIntentsExtension",
                 [core stringByAppendingString:@"Screen Time.app/Contents/PlugIns/ScreenTimeWidgetIntentsExtension.appex/Contents/MacOS/ScreenTimeWidgetIntentsExtension"])]},
        @{@"id": @"photos", @"parts": @[
            Part(@"com.apple.Photos.PhotosReliveWidget",
                 [apps stringByAppendingString:@"Photos.app/Contents/PlugIns/PhotosReliveWidget.appex/Contents/MacOS/PhotosReliveWidget"])]},
        @{@"id": @"home", @"parts": @[
            Part(@"com.apple.Home.HomeWidget.Interactive",
                 [apps stringByAppendingString:@"Home.app/Contents/PlugIns/HomeWidget.appex/Contents/MacOS/HomeWidget"]),
            Part(@"com.apple.Home.HomeEnergyWidgets",
                 [apps stringByAppendingString:@"Home.app/Contents/PlugIns/HomeEnergyWidgetsExtension.appex/Contents/MacOS/HomeEnergyWidgetsExtension"])]},
    ];
}

static NSString *RunPlugInKit(NSArray<NSString *> *arguments) {
    NSTask *task = [NSTask new];
    NSPipe *output = [NSPipe pipe];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pluginkit"];
    task.arguments = arguments;
    task.standardOutput = output;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:NULL]) return nil;

    NSData *result = [output.fileHandleForReading readDataToEndOfFile];
    [task waitUntilExit];
    if (task.terminationStatus != 0) return nil;
    return [[NSString alloc] initWithData:result encoding:NSUTF8StringEncoding];
}

static WidgetElection Election(NSString *bundle) {
    NSString *line = [RunPlugInKit(@[@"-m", @"-i", bundle])
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!line.length) return WidgetUnavailable;
    if ([line hasPrefix:@"-"]) return WidgetBlocked;
    if ([line hasPrefix:@"+"]) return WidgetAllowed;
    return WidgetDefault;
}

static NSArray<NSNumber *> *WidgetProcesses(NSString *path) {
    NSMutableArray<NSNumber *> *matches = [NSMutableArray array];
    int estimate = proc_listallpids(NULL, 0);
    if (estimate <= 0) return matches;

    int bytes = (estimate + 32) * (int)sizeof(pid_t);
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)bytes];
    pid_t *pids = buffer.mutableBytes;
    int count = proc_listallpids(pids, bytes);
    const char *expectedPath = path.fileSystemRepresentation;
    for (int i = 0; i < count; i++) {
        if (pids[i] <= 0) continue;
        char actual[PROC_PIDPATHINFO_MAXSIZE];
        if (proc_pidpath(pids[i], actual, sizeof actual) <= 0 || strcmp(actual, expectedPath) != 0) continue;
        struct proc_bsdinfo info = {0};
        if (proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &info, sizeof info) == sizeof info &&
            info.pbi_uid == getuid()) {
            [matches addObject:@(pids[i])];
        }
    }
    return matches;
}

// Ignores or uses every installed part of the widget. NO when no part could be changed.
static BOOL ApplyElection(NSDictionary *widget, BOOL blocked) {
    BOOL any = NO;
    for (NSDictionary *part in widget[@"parts"]) {
        NSString *bundle = part[@"bundle"];
        NSString *path = part[@"path"];
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) continue;
        WidgetElection before = Election(bundle);
        if (before == WidgetUnavailable) continue;
        WidgetElection desired = blocked ? WidgetBlocked : WidgetAllowed;
        if (before != desired) {
            if (!RunPlugInKit(@[@"-e", blocked ? @"ignore" : @"use", @"-i", bundle]) ||
                Election(bundle) != desired) return NO;
        }
        any = YES;

        if (blocked) {
            for (NSNumber *pid in WidgetProcesses(path)) {
                char actual[PROC_PIDPATHINFO_MAXSIZE];
                if (proc_pidpath(pid.intValue, actual, sizeof actual) > 0 &&
                    strcmp(actual, path.fileSystemRepresentation) == 0) kill(pid.intValue, SIGTERM);
            }
        }
    }
    return any;
}

static NSArray<NSDictionary *> *ReadWidgets(void) {
    NSMutableArray *states = [NSMutableArray array];
    for (NSDictionary *widget in SupportedWidgets()) {
        BOOL available = NO, blocked = YES, running = NO;
        for (NSDictionary *part in widget[@"parts"]) {
            WidgetElection state = Election(part[@"bundle"]);
            if (state == WidgetUnavailable) continue;
            available = YES;
            if (state != WidgetBlocked) blocked = NO;
            if (WidgetProcesses(part[@"path"]).count != 0) running = YES;
        }
        [states addObject:@{@"id": widget[@"id"], @"available": @(available),
                            @"blocked": @(available && blocked), @"running": @(running)}];
    }
    return states;
}

@interface LoopBackground ()
@property (nonatomic, strong) dispatch_queue_t worker;
@end

@implementation LoopBackground

- (instancetype)init {
    self = [super init];
    if (self) _worker = dispatch_queue_create("com.mskkhanh.Loop.widget-settings", DISPATCH_QUEUE_SERIAL);
    return self;
}

- (void)applyDefaults {
    dispatch_async(self.worker, ^{
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        for (NSDictionary *widget in SupportedWidgets()) {
            NSString *key = [@"BlockWidget." stringByAppendingString:widget[@"id"]];
            NSNumber *blocked = [defaults objectForKey:key] ?: @YES;
            ApplyElection(widget, blocked.boolValue);
        }
    });
}

- (void)readState:(void (^)(NSArray<NSDictionary *> *))reply {
    dispatch_async(self.worker, ^{
        NSArray *states = ReadWidgets();
        dispatch_async(dispatch_get_main_queue(), ^{ reply(states); });
    });
}

- (void)setBlocked:(BOOL)blocked forWidget:(NSString *)identifier
             reply:(void (^)(NSArray<NSDictionary *> *, BOOL))reply {
    dispatch_async(self.worker, ^{
        BOOL success = NO;
        for (NSDictionary *widget in SupportedWidgets()) {
            if (![widget[@"id"] isEqual:identifier]) continue;
            success = ApplyElection(widget, blocked);
            if (success) {
                NSString *key = [@"BlockWidget." stringByAppendingString:identifier];
                [NSUserDefaults.standardUserDefaults setBool:blocked forKey:key];
            }
            break;
        }
        NSArray *states = ReadWidgets();
        dispatch_async(dispatch_get_main_queue(), ^{ reply(states, success); });
    });
}

@end
