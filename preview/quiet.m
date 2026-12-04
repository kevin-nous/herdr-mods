// Loaded into a preview copy of Herdr (quiet.mjs) so a test window never takes your screen or keyboard.
// Herdr calls activateIgnoringOtherApps: itself, so `open -g -j` still brought it to the front (measured).
// - The app never activates: every activate call does nothing, and it is an accessory app (no Dock icon, no ⌘-Tab).
// - Its windows are fully transparent, without a shadow, and let every click through to the window under them.
// - It never asks for or posts a macOS notification (Herdr posts "Claude Code finished" ones): the new bundle id
//   would otherwise ask you for permission.
// - It still draws: its windows always report themselves visible, and App Nap is held off, so `herdr-app shot`
//   gets fresh frames.
#import <AppKit/AppKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>

static void swap(Class c, SEL sel, IMP imp, IMP *old) {
  Method m = class_getInstanceMethod(c, sel);
  if (!m) return;
  if (old) *old = method_getImplementation(m);
  method_setImplementation(m, imp);
}

static void noActivateFlag(id self, SEL _cmd, BOOL flag) {}
static void noActivate(id self, SEL _cmd) {}
static BOOL noActivateOptions(id self, SEL _cmd, NSUInteger options) { return NO; }

static IMP oldPolicy;
static BOOL accessoryPolicy(id self, SEL _cmd, NSInteger policy) {
  return ((BOOL (*)(id, SEL, NSInteger))oldPolicy)(self, _cmd, NSApplicationActivationPolicyAccessory);
}

static void hide(NSWindow *w) {
  if (w.alphaValue != 0) w.alphaValue = 0;
  if (!w.ignoresMouseEvents) w.ignoresMouseEvents = YES;
  if (w.hasShadow) w.hasShadow = NO;
}

static IMP oldOrder;
static void quietOrder(NSWindow *self, SEL _cmd, NSWindowOrderingMode place, NSInteger other) {
  hide(self);
  ((void (*)(id, SEL, NSWindowOrderingMode, NSInteger))oldOrder)(self, _cmd, place, other);
}

static IMP oldRegardless;
static void quietRegardless(NSWindow *self, SEL _cmd) {
  hide(self);
  ((void (*)(id, SEL))oldRegardless)(self, _cmd);
}

static IMP oldAlpha;
static void zeroAlpha(NSWindow *self, SEL _cmd, CGFloat a) {
  ((void (*)(id, SEL, CGFloat))oldAlpha)(self, _cmd, 0);
}

static void noAuthorization(id self, SEL _cmd, UNAuthorizationOptions o, void (^done)(BOOL, NSError *)) { if (done) done(NO, nil); }
static void noPost(id self, SEL _cmd, UNNotificationRequest *r, void (^done)(NSError *)) { if (done) done(nil); }

static NSWindowOcclusionState alwaysVisible(id self, SEL _cmd) { return NSWindowOcclusionStateVisible; }

// Clicks from a preview script, sent to this app's own window: posting them from outside needs the Accessibility
// permission and an active window. The script writes the file HERDR_QUIET_INPUT names (a temp file, renamed), one
// "click <x> <y>" a line, in points from the top left of a `herdr-app shot` (the window's content). The file is deleted
// once read, and <file>.done written: "done" when every line was played, else why not. A synthetic scroll wheel did not move
// a scroll area (GPUI drops mouse moves, so hover, for a window that is not key), so there is none.
static NSWindow *mainWindow(void) {
  for (NSWindow *w in NSApp.windows) if (w.isVisible && w.contentView) return w;
  return nil;
}

static void play(NSString *path) {
  NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
  if (!text) return;
  [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
  NSWindow *w = mainWindow();
  NSString *result = @"done";
  for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
    if (line.length == 0) continue;
    NSArray<NSString *> *f = [line componentsSeparatedByString:@" "];
    if (!w) { result = @"no window on screen yet"; break; }
    // "key <name>" presses one key; "type <text>" types the rest of the line, a character at a time.
    if ([f[0] isEqualToString:@"key"] || [f[0] isEqualToString:@"type"]) {
      NSDictionary<NSString *, NSArray *> *named = @{ @"enter": @[@36, @"\r"], @"tab": @[@48, @"\t"], @"escape": @[@53, @"\x1b"],
        @"down": @[@125, [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey]],
        @"up": @[@126, [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey]] };
      NSMutableArray<NSArray *> *keys = [NSMutableArray array];
      NSEventModifierFlags mods = 0;
      if ([f[0] isEqualToString:@"key"]) {
        NSString *name = f.count == 2 ? f[1] : @"";
        if ([name hasPrefix:@"cmd-"]) { mods = NSEventModifierFlagCommand; name = [name substringFromIndex:4]; }
        if ([name hasPrefix:@"shift-"]) { mods = NSEventModifierFlagShift; name = [name substringFromIndex:6]; }
        NSArray *k = named[name];
        if (!k) { result = [@"unknown key: " stringByAppendingString:line]; break; }
        [keys addObject:k];
      } else {
        NSString *text = [line substringFromIndex:5];
        for (NSUInteger i = 0; i < text.length; i++) [keys addObject:@[@0, [text substringWithRange:NSMakeRange(i, 1)]]];
      }
      for (NSArray *k in keys) {
        for (NSEventType type : (NSEventType[]){NSEventTypeKeyDown, NSEventTypeKeyUp}) {
          NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:mods timestamp:NSProcessInfo.processInfo.systemUptime
                                    windowNumber:w.windowNumber context:nil characters:k[1] charactersIgnoringModifiers:k[1]
                                       isARepeat:NO keyCode:[k[0] unsignedShortValue]];
          [w sendEvent:e];
        }
      }
      continue;
    }
    if (f.count != 3 || ![f[0] isEqualToString:@"click"]) { result = [@"not a click line: " stringByAppendingString:line]; break; }
    NSPoint at = NSMakePoint(f[1].doubleValue, w.contentView.frame.size.height - f[2].doubleValue);
    for (NSEventType type : (NSEventType[]){NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp}) {
      NSEvent *e = [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
      [w sendEvent:e];
    }
  }
  [result writeToFile:[path stringByAppendingString:@".done"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

__attribute__((constructor)) static void quiet(void) {
  Class app = [NSApplication class], win = [NSWindow class];
  swap(app, @selector(activateIgnoringOtherApps:), (IMP)noActivateFlag, NULL);
  swap(app, @selector(activate), (IMP)noActivate, NULL);
  swap(app, @selector(unhide:), (IMP)noActivateFlag, NULL);
  swap(app, @selector(setActivationPolicy:), (IMP)accessoryPolicy, &oldPolicy);
  swap([NSRunningApplication class], @selector(activateWithOptions:), (IMP)noActivateOptions, NULL);
  swap(win, @selector(orderWindow:relativeTo:), (IMP)quietOrder, &oldOrder);
  swap(win, @selector(orderFrontRegardless), (IMP)quietRegardless, &oldRegardless);
  swap(win, @selector(setAlphaValue:), (IMP)zeroAlpha, &oldAlpha);
  swap(win, @selector(occlusionState), (IMP)alwaysVisible, NULL);
  Class un = [UNUserNotificationCenter class];
  swap(un, @selector(requestAuthorizationWithOptions:completionHandler:), (IMP)noAuthorization, NULL);
  swap(un, @selector(addNotificationRequest:withCompletionHandler:), (IMP)noPost, NULL);
  static id activity;
  activity = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep | NSActivityLatencyCritical
                                                            reason:@"Herdr preview window"];
  NSString *input = NSProcessInfo.processInfo.environment[@"HERDR_QUIET_INPUT"];
  // Any activation that slips through leaves a file beside the input file, which quietReport() turns into a FAIL.
  NSString *activated = [[input stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"quiet-activated"];
  [[NSNotificationCenter defaultCenter] addObserverForName:NSApplicationDidBecomeActiveNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *n) {
    fprintf(stderr, "quiet: THE APP BECAME ACTIVE\n");
    if (input) [@"activated" writeToFile:activated atomically:YES encoding:NSUTF8StringEncoding error:nil];
  }];
  // Not into the programs the app starts (an unsigned node would load AppKit and this library).
  unsetenv("DYLD_INSERT_LIBRARIES");
  // A backstop for any window shown some other way; and the script's clicks, if it gave a file for them.
  dispatch_async(dispatch_get_main_queue(), ^{
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
      for (NSWindow *w in NSApp.windows) hide(w);
      if (input) play(input);
    }];
  });
}
