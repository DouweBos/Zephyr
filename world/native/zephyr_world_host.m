// Hands Zephyr World's frames to Zephyr's own window: with ZEPHYR_WORLD_EMBED=1 the renderer never shows its window,
// and shares the layer it draws into through a CAContext whose id GDScript reads from ZEPHYR_WORLD_CONTEXT and sends
// over the ride link, for Zephyr to show with a CALayerHost (the remote-layer pair Godot's editor embeds games with).
// A GDExtension with no classes: it acts at load, so it needs no binding layer.

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdint.h>
#include <stdlib.h>

@interface CAContext : NSObject
+ (instancetype)contextWithCGSConnection:(uint32_t)connection options:(NSDictionary *)options;
@property(readonly) uint32_t contextId;
@property(retain) CALayer *layer;
@end
extern uint32_t CGSMainConnectionID(void);
extern NSString *const kCAContextCIFilterBehavior;

typedef struct {
	int minimum_initialization_level;
	void *userdata;
	void (*initialize)(void *userdata, int level);
	void (*deinitialize)(void *userdata, int level);
} GDExtensionInitialization;

static CAContext *context;
static id activity;

static void ignore(id self, SEL _cmd, id sender) {}
static void ignore_plain(id self, SEL _cmd) {}
// Godot draws only windows it believes visible; this one stays offscreen but its frames are shown elsewhere.
static NSWindowOcclusionState always_visible_state(id self, SEL _cmd) { return NSWindowOcclusionStateVisible; }
static BOOL always_visible(id self, SEL _cmd) { return YES; }
// Zephyr sets the size; off screen, AppKit would otherwise clip it to the visible screen, cutting off the bottom.
static NSRect unconstrained(id self, SEL _cmd, NSRect frame, NSScreen *screen) { return frame; }

static void override(Class cls, SEL sel, IMP imp) {
	Method m = class_getInstanceMethod(cls, sel);
	if (!class_addMethod(cls, sel, imp, method_getTypeEncoding(m))) {
		method_setImplementation(class_getInstanceMethod(cls, sel), imp);
	}
}

static void share_layer(void) {
	for (NSWindow *window in NSApp.windows) {
		CALayer *layer = window.contentView.layer;
		if (![window isKindOfClass:NSClassFromString(@"GodotWindow")] || layer == nil) {
			continue;
		}
		if (context == nil) {
			context = [CAContext contextWithCGSConnection:CGSMainConnectionID() options:@{ kCAContextCIFilterBehavior : @"ignore" }];
			setenv("ZEPHYR_WORLD_CONTEXT", [NSString stringWithFormat:@"%u", context.contextId].UTF8String, 1);
		}
		// Godot may give its view a new layer after the first one is shared (as it sets the window up): the context
		// follows it under the same id, or Zephyr would show the old, empty layer and the ride would go black.
		if (context.layer != layer) {
			if (context.layer != nil) {
				NSLog(@"Zephyr World: the window's layer changed; sharing the new one");
			}
			context.layer = layer;
		}
		break;
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (context == nil ? 20 : 250) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ share_layer(); });
}

static void initialize(void *userdata, int level) {
	if (level != 0 || getenv("ZEPHYR_WORLD_EMBED") == NULL || strcmp(getenv("ZEPHYR_WORLD_EMBED"), "1") != 0) {
		return;
	}
	Class window = NSClassFromString(@"GodotWindow");
	if (window == nil) {
		return;
	}
	override(window, @selector(makeKeyAndOrderFront:), (IMP)ignore);
	override(window, @selector(orderFront:), (IMP)ignore);
	override(window, @selector(orderFrontRegardless), (IMP)ignore_plain);
	override(window, @selector(makeKeyWindow), (IMP)ignore_plain);
	override(window, @selector(occlusionState), (IMP)always_visible_state);
	override(window, @selector(isVisible), (IMP)always_visible);
	override(window, @selector(constrainFrameRect:toScreen:), (IMP)unconstrained);
	// No Dock icon or menu bar, never activated, and never napped while it draws for Zephyr.
	[NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
	override(object_getClass(NSApp), @selector(activateIgnoringOtherApps:), (IMP)ignore);
	activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityLatencyCritical reason:@"Drawing Zephyr's ride"];
	dispatch_async(dispatch_get_main_queue(), ^{ share_layer(); });
}

static void deinitialize(void *userdata, int level) {}

__attribute__((visibility("default"))) uint8_t zephyr_world_host_init(void *get_proc_address, void *library, GDExtensionInitialization *init) {
	init->minimum_initialization_level = 0;
	init->userdata = NULL;
	init->initialize = initialize;
	init->deinitialize = deinitialize;
	return 1;
}
