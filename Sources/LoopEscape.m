#import "LoopEscape.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

static OSStatus HandleEscape(EventHandlerCallRef handler, EventRef event, void *context) {
    [NSApp terminate:nil];
    return noErr;
}

void LoopTerminateOnEscape(void) {
    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    EventHotKeyID identifier = {'LoEs', 1};
    EventHotKeyRef key = NULL;
    if (InstallEventHandler(GetApplicationEventTarget(), HandleEscape, 1, &type, NULL, NULL) != noErr ||
        RegisterEventHotKey(kVK_Escape, 0, identifier, GetApplicationEventTarget(), 0, &key) != noErr) {
        NSLog(@"Loop Capture could not register Esc");
    }
}
