#import <Foundation/Foundation.h>
#import <libproc.h>

// Keep pointer-driven panels still while Loop or macOS is taking a screenshot.
static inline BOOL LoopScreenshotInProgress(void) {
    int count = proc_listallpids(NULL, 0);
    if (count <= 0) return NO;
    NSMutableData *buffer = [NSMutableData dataWithLength:((NSUInteger)count + 16) * sizeof(pid_t)];
    count = proc_listallpids(buffer.mutableBytes, (int)buffer.length);
    const pid_t *pids = buffer.bytes;
    for (int i = 0; i < count; i++) {
        if (pids[i] <= 0) continue;
        char name[2 * MAXCOMLEN + 1] = {0};
        if (proc_name(pids[i], name, sizeof name) <= 0) continue;
        if (!strcmp(name, "Loop Capture") || !strcmp(name, "screencaptureui") ||
            !strcmp(name, "screencapture") || !strcmp(name, "Screenshot")) return YES;
    }
    return NO;
}
