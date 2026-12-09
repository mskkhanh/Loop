#import "LoopGuard.h"
#import <libproc.h>
#import <mach/mach_time.h>
#import <signal.h>
#import <sys/proc_info.h>
#import <unistd.h>

static NSString *const SiriRule = @"siri";
static NSString *const CuaRule = @"cuaDriver";
static NSString *const LimaRule = @"lima";
static NSString *const ControlCenterRule = @"controlCenter";
static NSString *const StaleTestsRule = @"staleTests";
static NSString *const ControlCenterRestartKey = @"Guard.controlCenterRestarted";

// Older macOS runs Siri.app from com.apple.Siri.agent, newer macOS runs "Siri AI" from com.apple.campo.
static NSArray<NSString *> *SiriPaths(void) {
    return @[@"/System/Library/CoreServices/Siri.app/Contents/MacOS/Siri",
             @"/System/Applications/Siri AI.app/Contents/MacOS/Siri AI"];
}
static NSArray<NSString *> *SiriServices(void) { return @[@"com.apple.Siri.agent", @"com.apple.campo"]; }
static NSString *const AssistantDomain = @"com.apple.assistant.support";
static NSString *const AssistantKey = @"Assistant Enabled";
static NSString *const SiriPreviousKey = @"Guard.siriPreviousAssistant";

static const int TickSeconds = 15;
// Cua Driver is quit after 1 minute with no client, or after 5 minutes (as long as a Cua session) with no CPU use.
static const int CuaNoClientTicks = 4;
static const int CuaIdleTicks = 20;
static const uint64_t CuaBusyNanoseconds = 150 * NSEC_PER_MSEC;
// Claude Code must stay gone for 30 seconds before the VMs stop, so a quick restart keeps them.
static const int LimaGraceTicks = 2;
// Control Center leaks memory in macOS 27 (about 100 MB a day), so it is restarted once it passes 250 MB,
// and never more than once in 3 hours.
static const uint64_t ControlCenterLimitBytes = 250ull * 1024 * 1024;
static const NSTimeInterval ControlCenterGapSeconds = 3 * 60 * 60;
// A test helper whose test run is gone (its parent is launchd) and that is over an hour old is left over.
static const NSTimeInterval StaleTestSeconds = 60 * 60;

static NSArray<NSString *> *Rules(void) { return @[SiriRule, CuaRule, LimaRule, ControlCenterRule, StaleTestsRule]; }

static NSString *DefaultsKey(NSString *rule) { return [@"Guard." stringByAppendingString:rule]; }

static BOOL RuleEnabled(NSString *rule) {
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:DefaultsKey(rule)];
    return value ? value.boolValue : YES;
}

static BOOL RunTool(NSString *tool, NSArray<NSString *> *arguments, NSTimeInterval timeout, NSString **output) {
    NSTask *task = [NSTask new];
    NSPipe *pipe = [NSPipe pipe];
    task.executableURL = [NSURL fileURLWithPath:tool];
    task.arguments = arguments;
    task.standardOutput = pipe;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    task.terminationHandler = ^(NSTask *finished) { dispatch_semaphore_signal(done); };
    if (![task launchAndReturnError:NULL]) return NO;
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        [task terminate];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        return NO;
    }
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    if (output) *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    return task.terminationStatus == 0;
}

// Every process as @{pid, name, path}. Name is the command name macOS shows, path is the executable.
static NSArray<NSDictionary *> *Snapshot(void) {
    int estimate = proc_listallpids(NULL, 0);
    if (estimate <= 0) return @[];
    int bytes = (estimate + 32) * (int)sizeof(pid_t);
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)bytes];
    pid_t *pids = buffer.mutableBytes;
    int count = proc_listallpids(pids, bytes);
    NSMutableArray *list = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        if (pids[i] <= 0) continue;
        char name[2 * MAXCOMLEN + 1] = "";
        char path[PROC_PIDPATHINFO_MAXSIZE] = "";
        proc_name(pids[i], name, sizeof name);
        proc_pidpath(pids[i], path, sizeof path);
        [list addObject:@{
            @"pid": @(pids[i]),
            @"name": [NSString stringWithUTF8String:name] ?: @"",
            @"path": [NSString stringWithUTF8String:path] ?: @"",
        }];
    }
    return list;
}

static BOOL IsSiri(NSDictionary *process) { return [SiriPaths() containsObject:process[@"path"]]; }

static BOOL HasSiri(NSArray<NSDictionary *> *processes) {
    for (NSDictionary *process in processes) if (IsSiri(process)) return YES;
    return NO;
}

static BOOL HasName(NSArray<NSDictionary *> *processes, NSString *name) {
    for (NSDictionary *process in processes) if ([process[@"name"] isEqual:name]) return YES;
    return NO;
}

// Claude Code is the `claude` command, from the terminal installer or inside the Claude desktop app.
static BOOL IsClaudeCode(NSDictionary *process) {
    return [process[@"name"] isEqual:@"claude"] || [[process[@"path"] lastPathComponent] isEqual:@"claude"];
}

static BOOL IsCuaDriver(NSDictionary *process) {
    NSString *path = process[@"path"];
    return [path containsString:@"/CuaDriver.app/"] || [path containsString:@"/Cua Driver.app/"] ||
           [[process[@"name"] lowercaseString] hasPrefix:@"cua"];
}

static pid_t ParentOf(pid_t pid) {
    struct proc_bsdinfo info = {0};
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) == sizeof info ? (pid_t)info.pbi_ppid : -1;
}

static void Terminate(pid_t pid) {
    struct proc_bsdinfo info = {0};
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) == sizeof info &&
        info.pbi_uid == getuid()) kill(pid, SIGTERM);
}

static uint64_t CPUNanoseconds(pid_t pid) {
    struct rusage_info_v0 usage = {0};
    if (proc_pid_rusage(pid, RUSAGE_INFO_V0, (rusage_info_t *)&usage) != 0) return 0;
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    return (usage.ri_user_time + usage.ri_system_time) * timebase.numer / timebase.denom;
}

static BOOL IsStaleTest(NSDictionary *process) {
    if (![@[@"swiftpm-testing-helper", @"xctest"] containsObject:process[@"name"]]) return NO;
    pid_t pid = [process[@"pid"] intValue];
    struct proc_bsdinfo info = {0};
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info) return NO;
    return info.pbi_uid == getuid() && info.pbi_ppid == 1 &&
           NSDate.date.timeIntervalSince1970 - (NSTimeInterval)info.pbi_start_tvsec > StaleTestSeconds;
}

static BOOL IsControlCenter(NSDictionary *process) {
    return [process[@"path"] isEqual:@"/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"];
}

// What Activity Monitor shows as memory: the process's physical footprint.
static uint64_t FootprintBytes(pid_t pid) {
    struct rusage_info_v4 usage = {0};
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&usage) != 0) return 0;
    return usage.ri_phys_footprint;
}

// Disabling keeps launchd from starting Siri again, bootout stops the copy that is running.
// A plain SIGTERM is not enough: the services have KeepAlive and launchd restarts them.
static void StopSiriServices(BOOL stop) {
    for (NSString *name in SiriServices()) {
        NSString *service = [NSString stringWithFormat:@"gui/%u/%@", getuid(), name];
        RunTool(@"/bin/launchctl", @[stop ? @"disable" : @"enable", service], 10, NULL);
        if (stop) RunTool(@"/bin/launchctl", @[@"bootout", service], 10, NULL);
    }
}

static void ApplySiri(BOOL blocked) {
    NSUserDefaults *own = NSUserDefaults.standardUserDefaults;
    NSUserDefaults *assistant = [[NSUserDefaults alloc] initWithSuiteName:AssistantDomain];
    if (blocked) {
        // Remember the setting once so turning the rule off puts it back.
        if (![own objectForKey:SiriPreviousKey]) {
            id current = [assistant objectForKey:AssistantKey];
            [own setObject:[current isKindOfClass:NSNumber.class] ? current : @(-1) forKey:SiriPreviousKey];
        }
        [assistant setBool:NO forKey:AssistantKey];
        StopSiriServices(YES);
    } else {
        StopSiriServices(NO);
        NSNumber *previous = [own objectForKey:SiriPreviousKey];
        if (!previous) return;
        if (previous.integerValue < 0) [assistant removeObjectForKey:AssistantKey];
        else [assistant setBool:previous.boolValue forKey:AssistantKey];
        [own removeObjectForKey:SiriPreviousKey];
    }
}

static NSString *LimactlPath(NSString *seen) {
    NSArray *candidates = @[
        seen ?: @"",
        @"/opt/homebrew/bin/limactl",
        @"/usr/local/bin/limactl",
        [NSHomeDirectory() stringByAppendingPathComponent:@".local/bin/limactl"],
    ];
    for (NSString *path in candidates) {
        if (path.length && [NSFileManager.defaultManager isExecutableFileAtPath:path]) return path;
    }
    return nil;
}

static NSArray<NSString *> *RunningLimaInstances(NSString *limactl) {
    NSString *text = nil;
    NSMutableArray *names = [NSMutableArray array];
    if (!RunTool(limactl, @[@"list", @"--json"], 30, &text)) return names;
    // limactl prints one JSON object per line, or one array in other versions.
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        id json = line.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSArray *items = [json isKindOfClass:NSArray.class] ? json : (json ? @[json] : @[]);
        for (id item in items) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSString *name = item[@"name"];
            if ([item[@"status"] isEqual:@"Running"] && [name isKindOfClass:NSString.class]) [names addObject:name];
        }
    }
    return names;
}

static void StopLimaInstances(NSString *limactl) {
    for (NSString *name in RunningLimaInstances(limactl)) {
        if (RunTool(limactl, @[@"stop", name], 120, NULL)) continue;
        if ([RunningLimaInstances(limactl) containsObject:name]) {
            RunTool(limactl, @[@"stop", @"--force", name], 60, NULL);
        }
    }
}

@interface LoopGuard ()
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, strong) dispatch_queue_t limaQueue;
@property (nonatomic, strong, nullable) dispatch_source_t timer;
@end

@implementation LoopGuard {
    pid_t _cuaPid;
    uint64_t _cuaCPU;
    int _cuaQuietTicks;
    BOOL _claudeSeen;
    int _claudeGoneTicks;
    BOOL _stoppingLima;
    NSString *_limactl;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.mskkhanh.Loop.guard", DISPATCH_QUEUE_SERIAL);
        _limaQueue = dispatch_queue_create("com.mskkhanh.Loop.guard-lima", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)start {
    dispatch_async(self.queue, ^{
        if (RuleEnabled(SiriRule)) ApplySiri(YES);
    });
    self.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.queue);
    dispatch_source_set_timer(self.timer, DISPATCH_TIME_NOW, TickSeconds * NSEC_PER_SEC, 5 * NSEC_PER_SEC);
    __weak LoopGuard *weakSelf = self;
    dispatch_source_set_event_handler(self.timer, ^{ [weakSelf tick]; });
    dispatch_resume(self.timer);
}

- (void)tick {
    NSArray *processes = Snapshot();
    if (RuleEnabled(SiriRule)) [self stopSiri:processes];
    if (RuleEnabled(ControlCenterRule)) [self restartControlCenter:processes];
    // Nothing is left to save in an orphaned test run, and it ignores SIGTERM when it is stuck.
    if (RuleEnabled(StaleTestsRule)) {
        for (NSDictionary *process in processes) if (IsStaleTest(process)) kill([process[@"pid"] intValue], SIGKILL);
    }
    [self checkCuaDriver:processes];
    [self checkClaudeCode:processes];
}

// launchd starts Control Center again right away, with its memory back to about 30 MB.
- (void)restartControlCenter:(NSArray<NSDictionary *> *)processes {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (NSDate.date.timeIntervalSince1970 - [defaults doubleForKey:ControlCenterRestartKey] < ControlCenterGapSeconds) return;
    for (NSDictionary *process in processes) {
        if (!IsControlCenter(process) || FootprintBytes([process[@"pid"] intValue]) < ControlCenterLimitBytes) continue;
        Terminate([process[@"pid"] intValue]);
        [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:ControlCenterRestartKey];
    }
}

- (void)stopSiri:(NSArray<NSDictionary *> *)processes {
    if (!HasSiri(processes)) return;
    StopSiriServices(YES);
    for (NSDictionary *process in processes) if (IsSiri(process)) Terminate([process[@"pid"] intValue]);
}

- (void)checkCuaDriver:(NSArray<NSDictionary *> *)processes {
    // The daemon is the Cua Driver app, started by launchd. Its clients are `cua-driver` commands
    // run by Claude Code, ChatGPT or a terminal.
    pid_t daemon = 0;
    NSMutableArray<NSNumber *> *others = [NSMutableArray array];
    for (NSDictionary *process in processes) {
        if (!IsCuaDriver(process)) continue;
        pid_t pid = [process[@"pid"] intValue];
        if (!daemon && ParentOf(pid) == 1) daemon = pid;
        else [others addObject:@(pid)];
    }
    if (!daemon) {
        _cuaPid = 0;
        _cuaQuietTicks = 0;
        return;
    }

    int clients = 0;
    for (NSNumber *pid in others) if (ParentOf(pid.intValue) != daemon) clients++;
    uint64_t cpu = CPUNanoseconds(daemon);
    BOOL busy = daemon != _cuaPid || cpu < _cuaCPU || cpu - _cuaCPU > CuaBusyNanoseconds;
    _cuaPid = daemon;
    _cuaCPU = cpu;
    _cuaQuietTicks = busy ? 0 : _cuaQuietTicks + 1;

    int limit = clients ? CuaIdleTicks : CuaNoClientTicks;
    if (!RuleEnabled(CuaRule) || _cuaQuietTicks < limit) return;
    Terminate(daemon);
    _cuaQuietTicks = 0;
}

- (void)checkClaudeCode:(NSArray<NSDictionary *> *)processes {
    for (NSDictionary *process in processes) {
        if ([process[@"name"] isEqual:@"limactl"] && [process[@"path"] length]) _limactl = process[@"path"];
    }
    BOOL running = NO;
    for (NSDictionary *process in processes) if (IsClaudeCode(process)) running = YES;
    if (running) {
        _claudeSeen = YES;
        _claudeGoneTicks = 0;
        return;
    }
    // Only VMs from a Claude Code session that Loop watched end are stopped.
    if (!_claudeSeen || ++_claudeGoneTicks < LimaGraceTicks) return;
    _claudeSeen = NO;
    if (!RuleEnabled(LimaRule) || _stoppingLima) return;

    NSString *limactl = LimactlPath(_limactl);
    if (!limactl) return;
    _stoppingLima = YES;
    dispatch_async(self.limaQueue, ^{
        StopLimaInstances(limactl);
        dispatch_async(self.queue, ^{ self->_stoppingLima = NO; });
    });
}

- (NSArray<NSDictionary *> *)states {
    NSArray *processes = Snapshot();
    BOOL siri = HasSiri(processes);
    BOOL cua = NO;
    for (NSDictionary *process in processes) {
        if (IsCuaDriver(process) && ParentOf([process[@"pid"] intValue]) == 1) cua = YES;
    }
    BOOL lima = HasName(processes, @"limactl");
    BOOL bloated = NO;
    for (NSDictionary *process in processes) {
        if (IsControlCenter(process) && FootprintBytes([process[@"pid"] intValue]) >= ControlCenterLimitBytes) bloated = YES;
    }
    BOOL stale = NO;
    for (NSDictionary *process in processes) if (IsStaleTest(process)) stale = YES;
    NSDictionary *running = @{SiriRule: @(siri), CuaRule: @(cua), LimaRule: @(lima),
                              ControlCenterRule: @(bloated), StaleTestsRule: @(stale)};
    NSMutableArray *states = [NSMutableArray array];
    for (NSString *rule in Rules()) {
        [states addObject:@{@"id": rule, @"enabled": @(RuleEnabled(rule)), @"running": running[rule]}];
    }
    return states;
}

- (void)readState:(void (^)(NSArray<NSDictionary *> *))reply {
    dispatch_async(self.queue, ^{
        NSArray *states = [self states];
        dispatch_async(dispatch_get_main_queue(), ^{ reply(states); });
    });
}

- (void)setEnabled:(BOOL)enabled forRule:(NSString *)identifier
             reply:(void (^)(NSArray<NSDictionary *> *, BOOL))reply {
    dispatch_async(self.queue, ^{
        BOOL known = [Rules() containsObject:identifier];
        if (known) {
            [NSUserDefaults.standardUserDefaults setBool:enabled forKey:DefaultsKey(identifier)];
            if ([identifier isEqual:SiriRule]) ApplySiri(enabled);
            if ([identifier isEqual:CuaRule]) self->_cuaQuietTicks = 0;
        }
        NSArray *states = [self states];
        dispatch_async(dispatch_get_main_queue(), ^{ reply(states, known); });
    });
}

@end
