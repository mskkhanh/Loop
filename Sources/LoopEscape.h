#import <Foundation/Foundation.h>

// Quits the app when Esc is pressed, whichever app is in front. A Carbon hot key needs no permission.
// Loop Capture is a background app, so macOS may not make its panel the key window, for example when
// the Pomodoro window is open, and then Esc would go to the other window.
void LoopTerminateOnEscape(void);
