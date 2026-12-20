#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <Carbon/Carbon.h>

static BOOL atLogin;
static BOOL fromLoginEvent(void) {
    NSAppleEventDescriptor *event = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    return event.eventID == kAEOpenApplication &&
        [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue == keyAELaunchedAsLogInItem;
}
void sayit_watch_launch(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidFinishLaunchingNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                atLogin = fromLoginEvent();
            }];
    }
}
int sayit_at_login(void) { return atLogin || fromLoginEvent(); }
int sayit_login_enabled(void) {
    return SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
}
int sayit_login_set(int enabled) {
    SMAppService *service = SMAppService.mainAppService;
    if (enabled && service.status == SMAppServiceStatusEnabled) return 1;
    if (!enabled && service.status == SMAppServiceStatusNotRegistered) return 1;
    NSError *error = nil;
    BOOL ok=enabled ? [service registerAndReturnError:&error] : [service unregisterAndReturnError:&error];
    return ok && sayit_login_enabled()==enabled;
}
