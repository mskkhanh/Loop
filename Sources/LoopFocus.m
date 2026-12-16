#import "LoopFocus.h"
#import "LoopFocusFormat.h"
#import <signal.h>
#import <AppKit/AppKit.h>

static NSString *const WorkMinutesKey = @"Focus.workMinutes";
static NSString *const BreakMinutesKey = @"Focus.breakMinutes";
static NSString *const AppsKey = @"Focus.apps";
static NSString *const PhaseKey = @"Focus.phase";
static NSString *const StartKey = @"Focus.startedAt";
static NSString *const EndKey = @"Focus.endsAt";
static NSString *const PausedKey = @"Focus.paused";
static NSString *const RemainingKey = @"Focus.remaining";
static NSString *const TaskKey = @"Focus.task";
static NSString *const HistoryKey = @"Focus.history";
static NSString *const EventsKey = @"Focus.events";
static NSString *const PreAlertKey = @"Focus.preAlert";
static const NSTimeInterval PreAlertLead = 600;
static NSString *const PillTaskKey = @"Focus.pillTask";
static NSString *const PillClockKey = @"Focus.pillClock";

static NSString *const PhaseIdle = @"idle";
static NSString *const PhaseWork = @"work";
static NSString *const PhaseBreak = @"break";

static const NSInteger DefaultWork = 25, DefaultBreak = 5, MaxWork = 180, MaxBreak = 60, MaxApps = 8;
// A running app that does not quit (for example one that asks to save a document) is asked again after this.
static const NSTimeInterval RetrySeconds = 3;
// A focus period stopped within this time does not count.
static const NSTimeInterval MinimumSeconds = 5;

// Statistics are kept per day: "2026-12-09" -> @{seconds, sessions}. Sessions are finished focus periods.
static NSString *DayKey(NSDate *date) {
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd";
    });
    return [formatter stringFromDate:date];
}

static NSString *WeekdayLabel(NSDate *date) {
    NSInteger weekday = [NSCalendar.currentCalendar component:NSCalendarUnitWeekday fromDate:date];
    return weekday == 1 ? @"CN" : [NSString stringWithFormat:@"T%ld", (long)weekday];
}

@implementation LoopFocus {
    NSUserDefaults *_defaults;
    NSString *_phase;
    NSDate *_startedAt;
    NSDate *_endsAt;
    NSTimer *_timer;
    NSTimer *_eventTimer;
    BOOL _observing;
    NSMutableSet<NSNumber *> *_knownPids;   // processes that were already there when the focus period began
    NSMutableDictionary<NSNumber *, NSDate *> *_attempts;
    NSString *_message;
    NSNumber *_eventAdded;
    NSInteger _ticks;
    BOOL _paused;                 // the period keeps its phase, but the clock and the blocking are stopped
    NSTimeInterval _remaining;    // seconds left while paused
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _defaults = NSUserDefaults.standardUserDefaults;
    _attempts = [NSMutableDictionary dictionary];
    _phase = PhaseIdle;
    // A period that was running when Loop quit continues if its time has not run out.
    NSString *phase = [_defaults stringForKey:PhaseKey];
    NSDate *start = [NSDate dateWithTimeIntervalSince1970:[_defaults doubleForKey:StartKey]];
    NSDate *end = [NSDate dateWithTimeIntervalSince1970:[_defaults doubleForKey:EndKey]];
    BOOL running = [phase isEqual:PhaseWork] || [phase isEqual:PhaseBreak];
    if (running && [_defaults boolForKey:PausedKey]) {
        _phase = phase;
        _paused = YES;
        _remaining = MAX(1.0, [_defaults doubleForKey:RemainingKey]);
    } else if (running && end.timeIntervalSinceNow > 0) {
        _phase = phase;
        _startedAt = start;
        _endsAt = end;
    } else {
        // Loop was closed during a period that has already ended. A focus period still counts until it ended.
        if ([phase isEqual:PhaseWork]) {
            _startedAt = start;
            _endsAt = end;
            [self recordFinished:YES];
        }
        [self clear];
    }
    return self;
}

- (void)resume {
    [self refreshRuntime];
    [self changed];
    [self checkEventsAtStartup:YES];
    __weak LoopFocus *weakSelf = self;
    _eventTimer = [NSTimer timerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkEventsAtStartup:NO];
    }];
    _eventTimer.tolerance = 2;
    [NSRunLoop.mainRunLoop addTimer:_eventTimer forMode:NSRunLoopCommonModes];
}

- (NSInteger)workMinutes {
    NSInteger value = [_defaults integerForKey:WorkMinutesKey];
    return value < 1 ? DefaultWork : MIN(value, MaxWork);
}

- (NSInteger)breakMinutes {
    NSInteger value = [_defaults integerForKey:BreakMinutesKey];
    return value < 1 ? DefaultBreak : MIN(value, MaxBreak);
}

- (NSArray<NSDictionary *> *)apps {
    NSArray *apps = [_defaults arrayForKey:AppsKey];
    return [apps isKindOfClass:NSArray.class] ? apps : @[];
}

- (void)dealloc {
    [_eventTimer invalidate];
    if (_observing) [NSWorkspace.sharedWorkspace removeObserver:self forKeyPath:@"runningApplications"];
}

- (NSString *)phase { return _phase; }
- (BOOL)paused { return _paused; }

- (BOOL)working { return !_paused && [_phase isEqual:PhaseWork]; }

- (void)changed {
    if (self.onChange) self.onChange();
}

#pragma mark Phases

- (void)begin:(NSString *)phase {
    _phase = phase;
    _paused = NO;
    _startedAt = NSDate.date;
    _endsAt = [NSDate dateWithTimeIntervalSinceNow:60.0 * ([phase isEqual:PhaseWork] ? self.workMinutes : self.breakMinutes)];
    [_defaults setObject:phase forKey:PhaseKey];
    [_defaults setDouble:_startedAt.timeIntervalSince1970 forKey:StartKey];
    [_defaults setDouble:_endsAt.timeIntervalSince1970 forKey:EndKey];
    [self refreshRuntime];
    [self enforce];
}

- (void)clear {
    _phase = PhaseIdle;
    _paused = NO;
    _startedAt = nil;
    _endsAt = nil;
    [_defaults removeObjectForKey:PausedKey];
    [_defaults removeObjectForKey:RemainingKey];
    [_defaults removeObjectForKey:PhaseKey];
    [_defaults removeObjectForKey:StartKey];
    [_defaults removeObjectForKey:EndKey];
    [self refreshRuntime];
}

// The timer runs only while a period runs, and apps are watched only while it is a focus period.
- (void)refreshRuntime {
    BOOL running = ![_phase isEqual:PhaseIdle] && !_paused;
    if (running && !_timer) {
        __weak LoopFocus *weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
        _timer.tolerance = 0.2;
    } else if (!running) {
        [_timer invalidate];
        _timer = nil;
    }
    // The list of known processes lasts through a pause, so an app opened during a pause is still new when the clock continues.
    BOOL watching = [_phase isEqual:PhaseWork];
    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    if (watching && !_observing) {
        [center addObserver:self selector:@selector(applicationLaunched:)
                       name:NSWorkspaceDidLaunchApplicationNotification object:nil];
        // The list of running apps changes before the launch notification comes, which is the earliest sign of a new app.
        _knownPids = [NSMutableSet set];
        for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) [_knownPids addObject:@(app.processIdentifier)];
        [NSWorkspace.sharedWorkspace addObserver:self forKeyPath:@"runningApplications" options:NSKeyValueObservingOptionNew context:NULL];
        _observing = YES;
    } else if (!watching && _observing) {
        [center removeObserver:self name:NSWorkspaceDidLaunchApplicationNotification object:nil];
        [NSWorkspace.sharedWorkspace removeObserver:self forKeyPath:@"runningApplications"];
        _knownPids = nil;
        _observing = NO;
        [_attempts removeAllObjects];
    }
}

- (void)tick {
    if (_endsAt.timeIntervalSinceNow <= 0) {
        // After a sleep longer than the period, the next period starts now.
        BOOL wasWorking = self.working;
        if (wasWorking) [self recordFinished:YES];
        [self begin:wasWorking ? PhaseBreak : PhaseWork];
        [[NSSound soundNamed:@"Glass"] play];
        [self changed];
        return;
    }
    [self quitNewApps];
    [self enforce];
    if (self.onTick) self.onTick();
    // The statistics grow with the running focus period, so an open window gets them again now and then.
    if (++_ticks % 15 == 0) [self changed];
}

- (void)start {
    if ([_phase isEqual:PhaseIdle]) [self begin:PhaseWork];
}

// Pause keeps what is left of the period. Focus time so far is counted now, and apps are not blocked while paused.
- (void)pause {
    if ([_phase isEqual:PhaseIdle] || _paused) return;
    if (self.working) [self recordFinished:NO];
    _remaining = MAX(1.0, _endsAt.timeIntervalSinceNow);
    _paused = YES;
    _startedAt = nil;
    _endsAt = nil;
    [_defaults setBool:YES forKey:PausedKey];
    [_defaults setDouble:_remaining forKey:RemainingKey];
    [_defaults removeObjectForKey:StartKey];
    [_defaults removeObjectForKey:EndKey];
    [self refreshRuntime];
}

- (void)unpause {
    if (!_paused) return;
    _paused = NO;
    _startedAt = NSDate.date;
    _endsAt = [NSDate dateWithTimeIntervalSinceNow:_remaining];
    [_defaults removeObjectForKey:PausedKey];
    [_defaults removeObjectForKey:RemainingKey];
    [_defaults setDouble:_startedAt.timeIntervalSince1970 forKey:StartKey];
    [_defaults setDouble:_endsAt.timeIntervalSince1970 forKey:EndKey];
    [self refreshRuntime];
    [self enforce];
}

// Starts a new period, pauses a running one, or continues a paused one.
- (void)toggle {
    _message = nil;
    if ([_phase isEqual:PhaseIdle]) [self start];
    else if (_paused) [self unpause];
    else [self pause];
    [self changed];
}

- (void)stop {
    if (self.working) [self recordFinished:NO];
    [self clear];
}

#pragma mark Blocking

- (void)applicationLaunched:(NSNotification *)notification {
    [self quitNewApps];
    [self enforce];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (![keyPath isEqual:@"runningApplications"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self quitNewApps]; });
}

// An app that is opened during focus is killed at once with SIGKILL, as early as it shows up. (forceTerminate was
// measured to send only SIGTERM here, which an app can ignore, so the signal is sent directly.) It has nothing unsaved yet.
// The apps that were already running when the period began only get a normal quit request in enforce, so their
// open documents are not lost.
- (void)quitNewApps {
    if (!self.working || !_knownPids) return;
    NSSet *blocked = [NSSet setWithArray:[self.apps valueForKey:@"id"]];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        NSNumber *pid = @(app.processIdentifier);
        // The bundle id is not always known yet in the first moment, so the app is looked at again later.
        if ([_knownPids containsObject:pid] || !app.bundleIdentifier) continue;
        [_knownPids addObject:pid];
        if (!app.terminated && [blocked containsObject:app.bundleIdentifier]) kill(app.processIdentifier, SIGKILL);
    }
}

- (void)enforce {
    if (!self.working) return;
    NSSet *blocked = [NSSet setWithArray:[self.apps valueForKey:@"id"]];
    if (!blocked.count) return;
    NSDate *now = NSDate.date;
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        if (app.terminated || !app.bundleIdentifier || ![blocked containsObject:app.bundleIdentifier]) continue;
        NSDate *last = _attempts[@(app.processIdentifier)];
        if (last && [now timeIntervalSinceDate:last] < RetrySeconds) continue;
        _attempts[@(app.processIdentifier)] = now;
        [app terminate];
    }
}

- (void)addAppAtPath:(NSString *)path {
    NSBundle *bundle = [path.pathExtension isEqual:@"app"] ? [NSBundle bundleWithPath:path] : nil;
    NSString *identifier = bundle.bundleIdentifier;
    if (!identifier.length) {
        _message = @"Không đọc được app này.";
        return;
    }
    if ([identifier hasPrefix:@"com.mskkhanh.Loop"] || [identifier isEqual:@"com.apple.finder"]) {
        _message = @"Không thể chặn Loop hoặc Finder.";
        return;
    }
    NSMutableArray *apps = [self.apps mutableCopy];
    for (NSDictionary *app in apps) if ([app[@"id"] isEqual:identifier]) return;
    if (apps.count >= MaxApps) {
        _message = @"Chỉ chặn tối đa 8 app.";
        return;
    }
    NSString *name = [NSFileManager.defaultManager displayNameAtPath:path];
    if ([name.pathExtension isEqual:@"app"]) name = name.stringByDeletingPathExtension;
    [apps addObject:@{@"id": identifier, @"name": name}];
    [_defaults setObject:apps forKey:AppsKey];
}

#pragma mark Statistics

- (NSDictionary *)day:(NSString *)key {
    NSDictionary *history = [_defaults dictionaryForKey:HistoryKey];
    NSDictionary *day = history[key];
    return [day isKindOfClass:NSDictionary.class] ? day : @{};
}

// Adds the time of the focus period that is ending: until now, but never past the planned end.
- (void)recordFinished:(BOOL)finished {
    NSTimeInterval seconds = MIN(NSDate.date.timeIntervalSinceReferenceDate, _endsAt.timeIntervalSinceReferenceDate) -
                             _startedAt.timeIntervalSinceReferenceDate;
    if (seconds < MinimumSeconds) return;
    NSString *key = DayKey(NSDate.date);
    NSDictionary *day = [self day:key];
    NSMutableDictionary *history = [[_defaults dictionaryForKey:HistoryKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    history[key] = @{@"seconds": @([day[@"seconds"] doubleValue] + seconds),
                     @"sessions": @([day[@"sessions"] integerValue] + (finished ? 1 : 0))};
    [_defaults setObject:history forKey:HistoryKey];
}

// The focus period that runs now counts as it goes, before it is saved.
- (NSTimeInterval)runningSeconds {
    if (!self.working) return 0;
    return MAX(0.0, MIN(NSDate.date.timeIntervalSinceReferenceDate, _endsAt.timeIntervalSinceReferenceDate) -
                  _startedAt.timeIntervalSinceReferenceDate);
}

- (NSDictionary *)statistics {
    NSTimeInterval running = self.runningSeconds;
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *now = NSDate.date;
    NSMutableArray *days = [NSMutableArray array];
    double week = 0;
    for (NSInteger back = 6; back >= 0; back--) {
        NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitDay value:-back toDate:now options:0];
        double seconds = [[self day:DayKey(date)][@"seconds"] doubleValue] + (back == 0 ? running : 0);
        week += seconds;
        [days addObject:@{@"label": WeekdayLabel(date), @"seconds": @(seconds)}];
    }
    NSDictionary *today = [self day:DayKey(now)];
    return @{@"days": days, @"today": days.lastObject[@"seconds"], @"week": @(week),
             @"sessionsToday": today[@"sessions"] ?: @0};
}

#pragma mark Events

- (NSArray<NSDictionary *> *)events {
    return [_defaults arrayForKey:EventsKey] ?: @[];
}

// On unless switched off.
- (BOOL)preAlert { return [_defaults objectForKey:PreAlertKey] == nil || [_defaults boolForKey:PreAlertKey]; }

- (void)checkEventsAtStartup:(BOOL)startup {
    [self checkEventsAt:NSDate.date startup:startup];
}

// An event is announced ten minutes ahead ("pre") and again when it is due ("fired").
- (void)checkEventsAt:(NSDate *)now startup:(BOOL)startup {
    NSArray *events = self.events;
    NSMutableArray *updated = [NSMutableArray array];
    NSMutableArray *due = [NSMutableArray array];
    for (NSDictionary *stored in events) {
        if (![stored isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *event = stored;
        NSDate *date = LoopEventDate(event[@"date"], event[@"time"]);
        if (!date) {
            [updated addObject:event];
            continue;
        }
        NSTimeInterval late = [now timeIntervalSinceDate:date];
        BOOL fired = [event[@"fired"] boolValue];
        if (!fired && late >= 0) {
            NSMutableDictionary *copy = [event mutableCopy];
            copy[@"fired"] = @YES;
            event = copy;
            if (!startup || late <= 600) [due addObject:event];
        } else if (!fired && late >= -PreAlertLead && ![event[@"pre"] boolValue] && self.preAlert) {
            NSMutableDictionary *copy = [event mutableCopy];
            copy[@"pre"] = @YES;
            event = copy;
            // Minutes left, rounded up; only the copy handed to the overlay carries it.
            copy = [event mutableCopy];
            copy[@"early"] = @((NSInteger)ceil(-late / 60));
            [due addObject:copy];
        }
        [updated addObject:event];
    }
    if (![events isEqual:updated]) {
        [_defaults setObject:updated forKey:EventsKey];
        [self changed];
    }
    [due sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:YES],
                                [NSSortDescriptor sortDescriptorWithKey:@"time" ascending:YES]]];
    if (self.onEventDue) for (NSDictionary *event in due) self.onEventDue(event);
}

- (BOOL)saveEvent:(NSDictionary *)request updating:(BOOL)updating {
    NSMutableArray<NSDictionary *> *events = [self.events mutableCopy];
    if (!updating && events.count >= 200) {
        _message = @"Chỉ lưu tối đa 200 sự kiện.";
        return NO;
    }
    NSString *day = request[@"date"], *time = request[@"time"];
    NSString *title = request[@"title"], *notes = @"";
    NSDate *date = LoopEventDate(day, time);
    if (!date) {
        _message = @"Nhập giờ theo dạng HH:mm.";
        return NO;
    }
    if (![title isKindOfClass:NSString.class]) return NO;
    title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) {
        _message = @"Nhập tên sự kiện.";
        return NO;
    }
    NSString *identifier = updating ? request[@"id"] : NSUUID.UUID.UUIDString;
    // Adding within the current minute still allows its reminder.
    BOOL fired = date.timeIntervalSinceNow <= (updating ? 0 : -60);
    // Saved with ten minutes or less to go, there is nothing left to announce ahead.
    BOOL pre = date.timeIntervalSinceNow <= PreAlertLead;
    NSUInteger index = NSNotFound;
    if (updating) {
        index = [events indexOfObjectPassingTest:^BOOL(NSDictionary *event, NSUInteger i, BOOL *stop) {
            return [event[@"id"] isEqual:identifier];
        }];
        if (index == NSNotFound) {
            _message = @"Không tìm thấy sự kiện.";
            return NO;
        }
        NSDictionary *previous = events[index];
        notes = previous[@"notes"] ?: @"";
        if ([previous[@"date"] isEqual:day] && [previous[@"time"] isEqual:time]) {
            if ([previous[@"fired"] boolValue]) fired = YES;
            if ([previous[@"pre"] boolValue]) pre = YES;
        }
    }
    NSDictionary *event = @{@"id": identifier, @"date": day, @"time": time,
                            @"title": LoopTruncate(title, 60), @"notes": notes, @"fired": @(fired), @"pre": @(pre)};
    if (updating) events[index] = event;
    else [events addObject:event];
    [_defaults setObject:events forKey:EventsKey];
    return YES;
}

#pragma mark Commands and state

- (nullable NSString *)statusTitle {
    if ([_phase isEqual:PhaseIdle]) return nil;
    NSInteger left = MAX(0, (NSInteger)ceil(_paused ? _remaining : _endsAt.timeIntervalSinceNow));
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(left / 60), (long)(left % 60)];
}

- (NSString *)task {
    return [_defaults stringForKey:TaskKey] ?: @"";
}

- (BOOL)pillTask { return [_defaults boolForKey:PillTaskKey]; }
- (BOOL)pillClock { return [_defaults boolForKey:PillClockKey]; }

- (NSDictionary *)state {
    NSMutableDictionary *state = [@{@"phase": _phase, @"paused": @(_paused), @"remaining": @(_paused ? _remaining : 0), @"startedAt": @(_startedAt.timeIntervalSince1970), @"endsAt": @(_endsAt.timeIntervalSince1970),
             @"work": @(self.workMinutes), @"break": @(self.breakMinutes), @"apps": self.apps,
             @"task": self.task, @"stats": self.statistics, @"message": _message ?: @"",
             @"events": self.events, @"pillTask": @(self.pillTask), @"pillClock": @(self.pillClock), @"preAlert": @(self.preAlert)} mutableCopy];
    state[@"eventAdded"] = _eventAdded;
    return state;
}

- (void)handleCommand:(NSDictionary *)request {
    NSString *command = request[@"command"];
    _message = nil;
    if ([command isEqual:@"focusToggle"]) {
        [self toggle];
        return;
    } else if ([command isEqual:@"focusStop"]) {
        [self stop];
    } else if ([command isEqual:@"focusMinutes"]) {
        NSNumber *work = request[@"work"], *rest = request[@"break"];
        if ([work isKindOfClass:NSNumber.class]) [_defaults setInteger:MAX(1, MIN(work.integerValue, MaxWork)) forKey:WorkMinutesKey];
        if ([rest isKindOfClass:NSNumber.class]) [_defaults setInteger:MAX(1, MIN(rest.integerValue, MaxBreak)) forKey:BreakMinutesKey];
    } else if ([command isEqual:@"focusTask"]) {
        // Typed one key at a time, so it is stored without sending the whole state back.
        NSString *task = request[@"task"];
        if ([task isKindOfClass:NSString.class]) [_defaults setObject:LoopTruncate(task, 80) forKey:TaskKey];
        if (self.onTick) self.onTick();
        return;
    } else if ([command isEqual:@"focusPill"]) {
        NSNumber *task = request[@"task"], *clock = request[@"clock"];
        if ([task isKindOfClass:NSNumber.class]) [_defaults setBool:task.boolValue forKey:PillTaskKey];
        if ([clock isKindOfClass:NSNumber.class]) [_defaults setBool:clock.boolValue forKey:PillClockKey];
    } else if ([command isEqual:@"focusPreAlert"]) {
        NSNumber *on = request[@"on"];
        if ([on isKindOfClass:NSNumber.class]) [_defaults setBool:on.boolValue forKey:PreAlertKey];
    } else if ([command isEqual:@"focusEventAdd"] || [command isEqual:@"focusEventUpdate"]) {
        _eventAdded = @([self saveEvent:request updating:[command isEqual:@"focusEventUpdate"]]);
        [self changed];
        _eventAdded = nil;
        return;
    } else if ([command isEqual:@"focusEventDelete"]) {
        NSString *identifier = request[@"id"];
        if (![identifier isKindOfClass:NSString.class]) return;
        NSMutableArray *events = [self.events mutableCopy];
        for (NSDictionary *event in self.events) if ([event[@"id"] isEqual:identifier]) [events removeObject:event];
        [_defaults setObject:events forKey:EventsKey];
    } else if ([command isEqual:@"focusAddApps"]) {
        NSArray *paths = request[@"paths"];
        if ([paths isKindOfClass:NSArray.class]) {
            for (id path in paths) if ([path isKindOfClass:NSString.class]) [self addAppAtPath:path];
        }
        [self enforce];
    } else if ([command isEqual:@"focusRemoveApp"]) {
        NSString *identifier = request[@"id"];
        if (![identifier isKindOfClass:NSString.class]) return;
        NSMutableArray *apps = [self.apps mutableCopy];
        for (NSDictionary *app in self.apps) if ([app[@"id"] isEqual:identifier]) [apps removeObject:app];
        [_defaults setObject:apps forKey:AppsKey];
    }
    [self changed];
}

@end
