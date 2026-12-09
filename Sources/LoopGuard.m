#import "LoopGuard.h"
#import <libproc.h>
#import <mach/mach_time.h>
#import <signal.h>
#import <sys/proc_info.h>
#import <sys/sysctl.h>
#import <unistd.h>

static NSString *const SiriRule = @"siri";
static NSString *const CuaRule = @"cuaDriver";
static NSString *const LimaRule = @"lima";
static NSString *const ControlCenterRule = @"controlCenter";
static NSString *const StaleTestsRule = @"staleTests";
static NSString *const PythonServerRule = @"pythonServer";
static NSString *const AdGuardRule = @"adguard";
static NSString *const ControlCenterRestartKey = @"Guard.controlCenterRestarted";

// Only Siri.app, run by com.apple.Siri.agent. Never "Siri AI.app" (com.apple.campo): on macOS 27 it also
// hosts the Spotlight window that Command+Space opens, so quitting or disabling it breaks Spotlight.
static NSArray<NSString *> *SiriPaths(void) { return @[@"/System/Library/CoreServices/Siri.app/Contents/MacOS/Siri"]; }
static NSArray<NSString *> *SiriServices(void) { return @[@"com.apple.Siri.agent"]; }
static NSString *const AssistantDomain = @"com.apple.assistant.support";
static NSString *const AssistantKey = @"Assistant Enabled";
static NSString *const SiriPreviousKey = @"Guard.siriPreviousAssistant";

static const int TickSeconds = 15;
// Cua Driver is quit after 1 minute with no client, or after 5 minutes (as long as a Cua session) with no CPU use.
static const int CuaNoClientTicks = 4;
static const int CuaIdleTicks = 20;
static const uint64_t CuaBusyNanoseconds = 150 * NSEC_PER_MSEC;
// Claude Code must stay gone for 30 seconds before its VMs stop, so a quick restart keeps them.
static const int LimaGraceTicks = 2;
// A Lima VM or a python http.server with no use for 5 minutes is stopped. An idle VM uses about 130 ms of CPU
// per tick and an idle http.server about 2 ms, so these limits only count real work.
static const int IdleTicks = 20;
static const uint64_t VMBusyNanoseconds = 600 * NSEC_PER_MSEC;
static const uint64_t ServerBusyNanoseconds = 20 * NSEC_PER_MSEC;
// AdGuard is a login helper that macOS runs through launchd. Disable keeps it from starting at login.
static NSArray<NSString *> *AdGuardServices(void) {
    return @[@"TC3Q7MAJXF.com.adguard.safari.AdGuard.Helper", @"com.adguard.mac.adguard.loginhelper"];
}
// Control Center leaks memory in macOS 27 (about 100 MB a day), so it is restarted once it passes 250 MB,
// and never more than once in 3 hours.
static const uint64_t ControlCenterLimitBytes = 250ull * 1024 * 1024;
static const NSTimeInterval ControlCenterGapSeconds = 3 * 60 * 60;
// A test helper whose test run is gone (its parent is launchd) and that is over an hour old is left over.
static const NSTimeInterval StaleTestSeconds = 60 * 60;

static NSArray<NSString *> *Rules(void) {
    return @[SiriRule, CuaRule, LimaRule, ControlCenterRule, StaleTestsRule, PythonServerRule, AdGuardRule];
}

static NSString *DefaultsKey(NSString *rule) { return [@"Guard." stringByAppendingString:rule]; }

// Every rule is on until the user turns it off, except Siri: it stays off until the user turns it on.
static BOOL RuleEnabled(NSString *rule) {
    NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:DefaultsKey(rule)];
    return value ? value.boolValue : ![rule isEqual:SiriRule];
}

static BOOL RunToolWithEnvironment(NSString *tool, NSArray<NSString *> *arguments, NSDictionary<NSString *, NSString *> *environment,
                                   NSTimeInterval timeout, NSString **output) {
    NSTask *task = [NSTask new];
    if (environment) {
        NSMutableDictionary *merged = [NSProcessInfo.processInfo.environment mutableCopy];
        [merged addEntriesFromDictionary:environment];
        task.environment = merged;
    }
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

static BOOL RunTool(NSString *tool, NSArray<NSString *> *arguments, NSTimeInterval timeout, NSString **output) {
    return RunToolWithEnvironment(tool, arguments, nil, timeout, output);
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

// Disabling keeps launchd from starting a service again, bootout stops the copy that is running.
// A plain SIGTERM is not enough for Siri: the services have KeepAlive and launchd restarts them.
static void StopServices(NSArray<NSString *> *names, BOOL stop) {
    for (NSString *name in names) {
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
        StopServices(SiriServices(), YES);
    } else {
        StopServices(SiriServices(), NO);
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

// The command line of a process, found with sysctl.
static NSArray<NSString *> *Arguments(pid_t pid) {
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t size = 0;
    if (sysctl(mib, 3, NULL, &size, NULL, 0) != 0 || size <= sizeof(int)) return @[];
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (sysctl(mib, 3, data.mutableBytes, &size, NULL, 0) != 0 || size <= sizeof(int)) return @[];
    const char *bytes = data.bytes, *end = bytes + size;
    int count = 0;
    memcpy(&count, bytes, sizeof count);
    const char *cursor = bytes + sizeof count;
    while (cursor < end && *cursor) cursor++;   // the executable path
    while (cursor < end && !*cursor) cursor++;
    NSMutableArray *arguments = [NSMutableArray array];
    for (int i = 0; i < count && cursor < end; i++) {
        size_t length = strnlen(cursor, (size_t)(end - cursor));
        [arguments addObject:[[NSString alloc] initWithBytes:cursor length:length encoding:NSUTF8StringEncoding] ?: @""];
        cursor += length + 1;
    }
    return arguments;
}

// Running Lima VMs, found from their limactl hostagent process: @{pid, name, home}.
// Colima keeps its VM in ~/.colima/_lima, so the home folder is needed to stop the right VM.
static NSArray<NSDictionary *> *LimaHosts(NSArray<NSDictionary *> *processes) {
    NSMutableArray *hosts = [NSMutableArray array];
    for (NSDictionary *process in processes) {
        if (![process[@"name"] isEqual:@"limactl"]) continue;
        NSArray<NSString *> *arguments = Arguments([process[@"pid"] intValue]);
        NSUInteger flag = [arguments indexOfObject:@"--pidfile"];
        if (arguments.count < 2 || ![arguments[1] isEqual:@"hostagent"] || flag == NSNotFound || flag + 1 >= arguments.count) continue;
        NSString *instance = [arguments[flag + 1] stringByDeletingLastPathComponent];
        [hosts addObject:@{@"pid": process[@"pid"], @"name": instance.lastPathComponent,
                           @"home": instance.stringByDeletingLastPathComponent}];
    }
    return hosts;
}

// A docker, docker-compose, ssh (not the VM's own background connection) or `limactl shell` command is a client.
static BOOL HasLimaClient(NSArray<NSDictionary *> *processes) {
    for (NSDictionary *process in processes) {
        NSString *name = process[@"name"];
        if ([name isEqual:@"docker"] || [name isEqual:@"docker-compose"]) return YES;
        if (![name isEqual:@"ssh"] && ![name isEqual:@"limactl"]) continue;
        NSArray<NSString *> *arguments = Arguments([process[@"pid"] intValue]);
        if ([name isEqual:@"ssh"] && ![[arguments componentsJoinedByString:@" "] containsString:@"[mux]"]) return YES;
        if ([name isEqual:@"limactl"] && arguments.count > 1 && [arguments[1] isEqual:@"shell"]) return YES;
    }
    return NO;
}

// Containers that run in the background count as use. When docker cannot be reached the VM is not in use.
static BOOL HasRunningContainers(NSDictionary *host) {
    NSString *docker = nil;
    for (NSString *path in @[@"/opt/homebrew/bin/docker", @"/usr/local/bin/docker"]) {
        if ([NSFileManager.defaultManager isExecutableFileAtPath:path]) { docker = path; break; }
    }
    NSString *name = host[@"name"];
    NSString *profile = [name isEqual:@"colima"] ? @"default" : ([name hasPrefix:@"colima-"] ? [name substringFromIndex:7] : nil);
    NSMutableArray *sockets = [NSMutableArray array];
    if (profile) [sockets addObject:[NSHomeDirectory() stringByAppendingFormat:@"/.colima/%@/docker.sock", profile]];
    [sockets addObject:[host[@"home"] stringByAppendingFormat:@"/%@/sock/docker.sock", name]];
    for (NSString *socket in sockets) {
        NSString *text = nil;
        if (!docker || ![NSFileManager.defaultManager fileExistsAtPath:socket]) continue;
        NSDictionary *environment = @{@"DOCKER_HOST": [@"unix://" stringByAppendingString:socket]};
        if (RunToolWithEnvironment(docker, @[@"ps", @"-q"], environment, 15, &text) && text.length) return YES;
    }
    return NO;
}

static void StopLimaInstance(NSString *limactl, NSDictionary *host) {
    NSDictionary *environment = @{@"LIMA_HOME": host[@"home"]};
    if (RunToolWithEnvironment(limactl, @[@"stop", host[@"name"]], environment, 120, NULL)) return;
    RunToolWithEnvironment(limactl, @[@"stop", @"--force", host[@"name"]], environment, 60, NULL);
}

// A python http.server is `python -m http.server`.
static BOOL IsPythonServer(NSDictionary *process) {
    if (![[process[@"path"] lowercaseString] containsString:@"python"]) return NO;
    NSArray<NSString *> *arguments = Arguments([process[@"pid"] intValue]);
    NSUInteger flag = [arguments indexOfObject:@"-m"];
    return flag != NSNotFound && flag + 1 < arguments.count && [arguments[flag + 1] isEqual:@"http.server"];
}

static BOOL HasConnection(pid_t pid) {
    int bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
    if (bytes <= 0) return NO;
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)bytes];
    bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.mutableBytes, bytes);
    struct proc_fdinfo *fds = buffer.mutableBytes;
    for (int i = 0; i < bytes / (int)sizeof(struct proc_fdinfo); i++) {
        struct socket_fdinfo socket;
        if (fds[i].proc_fdtype != PROX_FDTYPE_SOCKET ||
            proc_pidfdinfo(pid, fds[i].proc_fd, PROC_PIDFDSOCKETINFO, &socket, sizeof socket) != sizeof socket) continue;
        if (socket.psi.soi_kind == SOCKINFO_TCP && socket.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_ESTABLISHED) return YES;
    }
    return NO;
}

static BOOL IsAdGuard(NSDictionary *process) {
    return [[process[@"name"] lowercaseString] containsString:@"adguard"] ||
           [[process[@"path"] lowercaseString] containsString:@"adguard"];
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
    BOOL _limaScanned;
    NSDictionary<NSNumber *, NSNumber *> *_limaFromClaude;   // hostagent pid -> started while Claude Code ran
    uint64_t _vmCPU;
    int _limaQuietTicks;
    NSDictionary<NSNumber *, NSDictionary *> *_servers;       // http.server pid -> @{cpu, quiet}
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
        if (RuleEnabled(AdGuardRule)) StopServices(AdGuardServices(), YES);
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
    if (RuleEnabled(AdGuardRule)) {
        for (NSDictionary *process in processes) {
            if (IsAdGuard(process)) { StopServices(AdGuardServices(), YES); break; }
        }
    }
    [self checkPythonServers:processes];
    [self checkCuaDriver:processes];
    [self checkLima:processes];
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
    StopServices(SiriServices(), YES);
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

// Closes a python http.server that has had no connection and almost no CPU for 5 minutes.
- (void)checkPythonServers:(NSArray<NSDictionary *> *)processes {
    NSMutableDictionary *next = [NSMutableDictionary dictionary];
    for (NSDictionary *process in processes) {
        if (!IsPythonServer(process)) continue;
        pid_t pid = [process[@"pid"] intValue];
        uint64_t cpu = CPUNanoseconds(pid);
        NSDictionary *before = _servers[@(pid)];
        uint64_t previous = [before[@"cpu"] unsignedLongLongValue];
        BOOL busy = !before || cpu < previous || cpu - previous > ServerBusyNanoseconds || HasConnection(pid);
        int quiet = busy ? 0 : [before[@"quiet"] intValue] + 1;
        if (quiet >= IdleTicks && RuleEnabled(PythonServerRule)) {
            Terminate(pid);
            continue;
        }
        next[@(pid)] = @{@"cpu": @(cpu), @"quiet": @(quiet)};
    }
    _servers = next;
}

// A Lima VM stops after 5 minutes with no use, whoever started it. A VM that was started while Claude Code ran
// also stops 30 seconds after the last Claude Code process exits. Loop never stops a VM from starting.
- (void)checkLima:(NSArray<NSDictionary *> *)processes {
    for (NSDictionary *process in processes) {
        if ([process[@"name"] isEqual:@"limactl"] && [process[@"path"] length]) _limactl = process[@"path"];
    }
    BOOL claude = NO;
    for (NSDictionary *process in processes) if (IsClaudeCode(process)) claude = YES;
    NSArray *hosts = LimaHosts(processes);
    NSMutableDictionary *fromClaude = [NSMutableDictionary dictionary];
    for (NSDictionary *host in hosts) {
        // A VM that was already running when Loop opened is not known to belong to Claude Code.
        fromClaude[host[@"pid"]] = _limaFromClaude[host[@"pid"]] ?: @(_limaScanned && claude);
    }
    _limaFromClaude = fromClaude;
    _limaScanned = YES;

    if (claude) {
        _claudeSeen = YES;
        _claudeGoneTicks = 0;
    } else if (_claudeSeen && ++_claudeGoneTicks >= LimaGraceTicks) {
        _claudeSeen = NO;
        NSMutableArray *owned = [NSMutableArray array];
        for (NSDictionary *host in hosts) if ([fromClaude[host[@"pid"]] boolValue]) [owned addObject:host];
        [self stopLima:owned idle:NO];
    }

    uint64_t cpu = 0;
    for (NSDictionary *process in processes) {
        if ([process[@"path"] containsString:@"com.apple.Virtualization.VirtualMachine"]) cpu += CPUNanoseconds([process[@"pid"] intValue]);
    }
    BOOL busy = cpu < _vmCPU || cpu - _vmCPU > VMBusyNanoseconds || HasLimaClient(processes);
    _vmCPU = cpu;
    _limaQuietTicks = busy || !hosts.count ? 0 : _limaQuietTicks + 1;
    if (_limaQuietTicks < IdleTicks) return;
    _limaQuietTicks = 0;
    [self stopLima:hosts idle:YES];
}

- (void)stopLima:(NSArray<NSDictionary *> *)hosts idle:(BOOL)idle {
    NSString *limactl = LimactlPath(_limactl);
    if (!hosts.count || !limactl || _stoppingLima || !RuleEnabled(LimaRule)) return;
    _stoppingLima = YES;
    dispatch_async(self.limaQueue, ^{
        for (NSDictionary *host in hosts) {
            if (!idle || !HasRunningContainers(host)) StopLimaInstance(limactl, host);
        }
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
    BOOL lima = LimaHosts(processes).count != 0;
    BOOL server = NO, adguard = NO;
    for (NSDictionary *process in processes) {
        if (IsPythonServer(process)) server = YES;
        if (IsAdGuard(process)) adguard = YES;
    }
    BOOL bloated = NO;
    for (NSDictionary *process in processes) {
        if (IsControlCenter(process) && FootprintBytes([process[@"pid"] intValue]) >= ControlCenterLimitBytes) bloated = YES;
    }
    BOOL stale = NO;
    for (NSDictionary *process in processes) if (IsStaleTest(process)) stale = YES;
    NSDictionary *running = @{SiriRule: @(siri), CuaRule: @(cua), LimaRule: @(lima),
                              ControlCenterRule: @(bloated), StaleTestsRule: @(stale),
                              PythonServerRule: @(server), AdGuardRule: @(adguard)};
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
            if ([identifier isEqual:AdGuardRule]) StopServices(AdGuardServices(), enabled);
        }
        NSArray *states = [self states];
        dispatch_async(dispatch_get_main_queue(), ^{ reply(states, known); });
    });
}

@end
