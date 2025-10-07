#include "../include/Common.h"
#include <napi.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <string>
#include <cctype>

#ifdef PLATFORM_OSX
#import <AppKit/AppKit.h>

// Simple registry so JS can still address a view by numeric id.
struct GlassViewEntry {
  NSView *glass;
  NSView *background;
  NSView *container;
};

static std::map<int, GlassViewEntry> g_glassViews;
static int g_nextViewId = 0;

// Keys for objc-associated views on a container
static const void *kGlassEffectKey = &kGlassEffectKey;
static const void *kBackgroundViewKey = &kBackgroundViewKey;

// Utility: convert #RRGGBB or #RRGGBBAA to NSColor* (sRGB)
static NSColor* ColorFromHexNSString(NSString* hex)
{
  NSString* cleaned = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
  if ([cleaned hasPrefix:@"#"]) cleaned = [cleaned substringFromIndex:1];
  if (cleaned.length != 6 && cleaned.length != 8) return nil;

  unsigned int rgba = 0;
  NSScanner* scanner = [NSScanner scannerWithString:cleaned];
  if (![scanner scanHexInt:&rgba]) return nil;

  CGFloat r,g,b,a;
  if (cleaned.length == 6) {
    r = ((rgba & 0xFF0000) >> 16) / 255.0;
    g = ((rgba & 0x00FF00) >> 8)  / 255.0;
    b =  (rgba & 0x0000FF)        / 255.0;
    a = 1.0;
  } else {
    r = ((rgba & 0xFF000000) >> 24) / 255.0;
    g = ((rgba & 0x00FF0000) >> 16) / 255.0;
    b = ((rgba & 0x0000FF00) >> 8)  / 255.0;
    a =  (rgba & 0x000000FF)        / 255.0;
  }
  return [NSColor colorWithRed:r green:g blue:b alpha:a];
}

#pragma mark - Registry Helpers

static void EraseEntryForGlass(NSView *glass) {
  if (!glass) return;
  for (auto it = g_glassViews.begin(); it != g_glassViews.end(); ++it) {
    if (it->second.glass == glass) {
      g_glassViews.erase(it);
      return;
    }
  }
}

static void RegisterGlassView(int viewId, NSView *container, NSView *glass, NSView *background) {
  GlassViewEntry entry;
  entry.glass = glass;
  entry.background = background;
  entry.container = container;
  g_glassViews[viewId] = entry;
}

static GlassViewEntry *LookupEntry(int viewId) {
  auto it = g_glassViews.find(viewId);
  if (it == g_glassViews.end()) return nullptr;
  return &it->second;
}

#pragma mark - View Helpers

static NSView *CreateGlassView(NSRect frame, bool opaque, NSBox **outBackground, NSAutoresizingMaskOptions mask) {
  if (outBackground) *outBackground = nil;

  NSView *glass = nil;
  Class glassCls = NSClassFromString(@"NSGlassEffectView");
  if (glassCls) {
    glass = [[glassCls alloc] initWithFrame:frame];

    if (opaque && outBackground) {
      NSBox *backgroundView = [[NSBox alloc] initWithFrame:frame];
      backgroundView.autoresizingMask = mask;
      backgroundView.boxType = NSBoxCustom;
      backgroundView.borderType = NSNoBorder;
      backgroundView.fillColor = [NSColor windowBackgroundColor];
      backgroundView.wantsLayer = YES;
      *outBackground = backgroundView;
    }
  } else {
    NSVisualEffectView *visual = [[NSVisualEffectView alloc] initWithFrame:frame];
    visual.autoresizingMask = mask;
    visual.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    visual.material = NSVisualEffectMaterialUnderWindowBackground;
    visual.state = NSVisualEffectStateActive;
    glass = visual;

    if (opaque && outBackground) {
      NSBox *backgroundView = [[NSBox alloc] initWithFrame:frame];
      backgroundView.autoresizingMask = mask;
      backgroundView.boxType = NSBoxCustom;
      backgroundView.borderType = NSNoBorder;
      backgroundView.fillColor = [NSColor windowBackgroundColor];
      backgroundView.wantsLayer = YES;
      *outBackground = backgroundView;
    }
  }

  glass.autoresizingMask = mask;
  glass.ignoresMouseEvents = YES;
  if (outBackground && *outBackground) {
    NSView *background = *outBackground;
    background.ignoresMouseEvents = YES;
  }
  return glass;
}

#define RUN_ON_MAIN(block)                                  \
  if ([NSThread isMainThread]) {                            \
    block();                                                \
  } else {                                                  \
    dispatch_sync(dispatch_get_main_queue(), block);        \
  }

/*!
 * AddGlassEffectView
 * -----------------
 * Creates an `NSGlassEffectView` (private) and inserts it behind the contentView
 * of the supplied Electron window. The handle received from JavaScript is the
 * pointer to the Cocoa `NSView` that backs the BrowserWindow. The view is
 * retained in a small registry so that we can manipulate or remove it later if
 * required. The function returns an integer identifier that can be used from
 * JavaScript.
 *
 * Returns –1 on error.
 */
extern "C" int AddGlassEffectView(unsigned char *buffer, bool opaque) {
  if (!buffer) {
    return -1;
  }

  __block int resultId = -1;

  RUN_ON_MAIN(^{
    NSView *rootView = *reinterpret_cast<NSView **>(buffer);
    if (!rootView) return;

    // Find the proper container - avoid NSThemeFrame
    NSView *container = rootView;

    // Remove previous glass and background views (if any)
    NSView *oldGlass = objc_getAssociatedObject(container, kGlassEffectKey);
    if (oldGlass) {
      [oldGlass removeFromSuperview];
      EraseEntryForGlass(oldGlass);
    }

    NSView *oldBackground = objc_getAssociatedObject(container, kBackgroundViewKey);
    if (oldBackground) [oldBackground removeFromSuperview];

    NSRect bounds = container.bounds;

    NSBox *backgroundView = nil;
    NSView *glass = CreateGlassView(bounds, opaque, &backgroundView, NSViewWidthSizable | NSViewHeightSizable);
    if (!glass) return;

    if (backgroundView) {
      [container addSubview:backgroundView positioned:NSWindowBelow relativeTo:nil];
    }

    [container addSubview:glass positioned:(backgroundView ? NSWindowAbove : NSWindowBelow) relativeTo:backgroundView];

    // Associate views with the container for cleanup
    objc_setAssociatedObject(container, kGlassEffectKey, glass, OBJC_ASSOCIATION_RETAIN);
    if (backgroundView) {
      objc_setAssociatedObject(container, kBackgroundViewKey, backgroundView, OBJC_ASSOCIATION_RETAIN);
    } else {
      objc_setAssociatedObject(container, kBackgroundViewKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }

    int id = g_nextViewId++;
    RegisterGlassView(id, container, glass, backgroundView);
    resultId = id;
  });

  return resultId;
}

extern "C" int AddGlassEffectSubview(unsigned char *buffer, double x, double y, double width, double height, bool opaque) {
  if (!buffer) {
    return -1;
  }

  __block int resultId = -1;

  RUN_ON_MAIN(^{
    NSView *rootView = *reinterpret_cast<NSView **>(buffer);
    if (!rootView) return;

    NSView *container = rootView;
    NSRect bounds = container.bounds;

    CGFloat originY = bounds.size.height - (y + height);
    NSRect frame = NSMakeRect(x, originY, width, height);

    NSBox *backgroundView = nil;
    NSView *glass = CreateGlassView(frame, opaque, &backgroundView, NSViewNotSizable);
    if (!glass) return;

    if (backgroundView) {
      [container addSubview:backgroundView positioned:NSWindowBelow relativeTo:nil];
      [container addSubview:glass positioned:NSWindowAbove relativeTo:backgroundView];
    } else {
      [container addSubview:glass positioned:NSWindowBelow relativeTo:nil];
    }

    int id = g_nextViewId++;
    RegisterGlassView(id, container, glass, backgroundView);
    resultId = id;
  });

  return resultId;
}

extern "C" void SetGlassViewFrame(int viewId, double x, double y, double width, double height) {
  RUN_ON_MAIN(^{
    GlassViewEntry *entry = LookupEntry(viewId);
    if (!entry) return;

    NSView *glass = entry->glass;
    if (!glass) return;

    NSView *container = entry->container ? entry->container : glass.superview;
    if (!container) return;

    NSRect bounds = container.bounds;
    CGFloat originY = bounds.size.height - (y + height);
    NSRect frame = NSMakeRect(x, originY, width, height);

    [glass setFrame:frame];
    if (entry->background) {
      [entry->background setFrame:frame];
    }
  });
}

// Configure glass view by id
extern "C" void ConfigureGlassView(int viewId, double cornerRadius, const char* tintHex) {
  RUN_ON_MAIN(^{
    GlassViewEntry *entry = LookupEntry(viewId);
    if (!entry) return;
    NSView* glass = entry->glass;
    if (!glass) return;

    // Corner radius via CALayer
    glass.wantsLayer = YES;
    glass.layer.cornerRadius = cornerRadius;
    glass.layer.masksToBounds = YES;

    // corner radius for the background view
    NSView* backgroundView = entry->background;
    if (backgroundView) {
      backgroundView.wantsLayer = YES;
      backgroundView.layer.cornerRadius = cornerRadius;
      backgroundView.layer.masksToBounds = YES;
    }

    if (tintHex && strlen(tintHex) > 0) {
      NSString* hex = [NSString stringWithUTF8String:tintHex];
      NSColor* c = ColorFromHexNSString(hex);
      if (c && [glass respondsToSelector:@selector(setTintColor:)]) {
        [(id)glass setTintColor:c];
      } else if (c) {
        glass.layer.backgroundColor = c.CGColor;
      }
    }
  });
}

// -----------------------------------------------------------------------------
// Dynamically set private properties on a previously created glass view
// -----------------------------------------------------------------------------

// Helper that converts a C-string key (e.g. "variant") into the Objective-C
// selector for its private setter (e.g. set_variant:). It automatically adds
// the leading underscore when missing.
static SEL SetterFromKey(const std::string &key, bool privateVariant) {
  std::string name;
  if (privateVariant) {
    // ensure leading underscore
    if (!key.empty() && key.front() != '_')
      name = "_" + key;
    else
      name = key;
    name = "set" + name;
  } else {
    // camel-case public variant: set + CapitalizedFirst + rest
    if (key.empty()) return nil;
    name = "set";
    name += toupper(key[0]);
    name += key.substr(1);
  }
  name += ":";
  return sel_registerName(name.c_str());
}

static SEL ResolveSetter(id obj, const char* cKey) {
  if (!cKey) return nil;
  std::string key(cKey);
  if (key.empty()) return nil;
  // Try private style first (set_<key>:)
  SEL sel = SetterFromKey(key, true);
  if ([obj respondsToSelector:sel]) return sel;
  // Then try public style (setKey:)
  sel = SetterFromKey(key, false);
  if ([obj respondsToSelector:sel]) return sel;
  return nil;
}

extern "C" void SetGlassViewIntProperty(int viewId, const char* key, long long value) {
#ifdef PLATFORM_OSX
  RUN_ON_MAIN(^{
    GlassViewEntry *entry = LookupEntry(viewId);
    if (!entry) return;
    NSView* glass = entry->glass;
    if (!glass) return;

    SEL sel = ResolveSetter(glass, key);
    if (!sel) return;
    if ([glass respondsToSelector:sel]) {
      ((void (*)(id, SEL, long long))objc_msgSend)(glass, sel, value);
    }
  });
#endif
}

extern "C" void SetGlassViewStringProperty(int viewId, const char* key, const char* value) {
#ifdef PLATFORM_OSX
  RUN_ON_MAIN(^{
    GlassViewEntry *entry = LookupEntry(viewId);
    if (!entry) return;
    NSView* glass = entry->glass;
    if (!glass) return;

    SEL sel = ResolveSetter(glass, key);
    if (!sel) return;
    if ([glass respondsToSelector:sel]) {
      NSString* val = value ? [NSString stringWithUTF8String:value] : @"";
      ((void (*)(id, SEL, id))objc_msgSend)(glass, sel, val);
    }
  });
#endif
}
#endif // PLATFORM_OSX 