#import "LoopChannel.h"
#import <signal.h>

@interface LoopChannel ()
@property (nonatomic, strong) NSFileHandle *input;
@property (nonatomic, strong) NSFileHandle *output;
@property (nonatomic, strong) NSMutableData *pending;
@property (nonatomic, strong) dispatch_queue_t writer;
@property (nonatomic, copy, nullable) void (^handler)(NSDictionary * _Nullable);
@end

@implementation LoopChannel

- (instancetype)initWithInput:(NSFileHandle *)input output:(NSFileHandle *)output {
    self = [super init];
    if (!self) return nil;
    _input = input;
    _output = output;
    _pending = [NSMutableData data];
    _writer = dispatch_queue_create("Loop.pipe", DISPATCH_QUEUE_SERIAL);
    signal(SIGPIPE, SIG_IGN);
    return self;
}

- (void)receive:(void (^)(NSDictionary * _Nullable))handler {
    self.handler = handler;
    __weak LoopChannel *weakSelf = self;
    self.input.readabilityHandler = ^(NSFileHandle *file) {
        NSData *chunk = [file availableData];
        if (chunk.length == 0) file.readabilityHandler = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf processChunk:chunk];
        });
    };
}

- (void)processChunk:(NSData *)chunk {
    if (!self.handler) return;
    if (chunk.length == 0) {
        self.handler(nil);
        return;
    }

    [self.pending appendData:chunk];
    const uint8_t *bytes = self.pending.bytes;
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < self.pending.length; i++) {
        if (bytes[i] != '\n') continue;
        NSData *line = [NSData dataWithBytes:bytes + start length:i - start];
        id message = [NSJSONSerialization JSONObjectWithData:line options:0 error:NULL];
        if ([message isKindOfClass:NSDictionary.class] && self.handler) self.handler(message);
        start = i + 1;
    }
    if (start) [self.pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
}

- (void)send:(NSDictionary *)message {
    NSData *json = [NSJSONSerialization dataWithJSONObject:message options:0 error:NULL];
    if (!json) return;
    NSMutableData *line = [json mutableCopy];
    [line appendBytes:"\n" length:1];
    NSFileHandle *output = self.output;
    dispatch_async(self.writer, ^{
        [output writeData:line error:NULL];
    });
}

- (void)close {
    self.handler = nil;
    self.input.readabilityHandler = nil;
    [self.input closeAndReturnError:NULL];
    NSFileHandle *output = self.output;
    dispatch_async(self.writer, ^{
        [output closeAndReturnError:NULL];
    });
}

@end
