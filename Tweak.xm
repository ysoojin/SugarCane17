#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <stdlib.h>

static char SCLabelKey;

static UIView *SCFindExactSlider(UIView *view) {
    if (view.hidden || view.alpha < 0.05) return nil;
    if ([NSStringFromClass(view.class) isEqualToString:@"MRUContinuousSliderView"]) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SCFindExactSlider(child);
        if (found) return found;
    }
    return nil;
}

static UIView *SCFindSlider(UIView *view) {
    if (view.hidden || view.alpha < 0.05) return nil;
    NSString *name = NSStringFromClass(view.class).lowercaseString;
    CGFloat w = CGRectGetWidth(view.bounds), h = CGRectGetHeight(view.bounds);
    if (w >= 24 && h >= 50 && h > w * 1.15 &&
        ([name containsString:@"slider"] || [name containsString:@"continuous"] ||
         [view isKindOfClass:UIControl.class])) return view;
    for (UIView *child in view.subviews) {
        UIView *found = SCFindSlider(child);
        if (found) return found;
    }
    return nil;
}

static float SCVolume(UIView *slider) {
    SEL sel = @selector(value);
    Method method = class_getInstanceMethod(slider.class, sel);
    if (method && method_getNumberOfArguments(method) == 2) {
        char type[16] = {0};
        method_getReturnType(method, type, sizeof(type));
        if (type[0] == 'f') {
            float v = ((float (*)(id, SEL))objc_msgSend)(slider, sel);
            if (isfinite(v) && v >= 0 && v <= 1) return v;
        } else if (type[0] == 'd') {
            double v = ((double (*)(id, SEL))objc_msgSend)(slider, sel);
            if (isfinite(v) && v >= 0 && v <= 1) return (float)v;
        }
    }
    return [AVAudioSession sharedInstance].outputVolume;
}

// Quantize only user actions inside the two Control Center modules.
static UIViewController *SCModule(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        UIResponder *r = v.nextResponder;
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *name = NSStringFromClass(r.class);
        if ([name isEqualToString:@"CCUIDisplayModuleViewController"] ||
            [name isEqualToString:@"MRUVolumeViewController"]) {
            UIViewController *c = (UIViewController *)r;
            // Exclude volume views outside the Control Center.
            for (UIView *p = v.superview; p; p = p.superview) {
                NSString *a = NSStringFromClass(p.class);
                NSString *b = NSStringFromClass(p.nextResponder.class);
                if ([a hasPrefix:@"CCUI"] || [b hasPrefix:@"CCUI"]) return c;
            }
        }
    }
    return nil;
}

static __weak UIViewController *SCTouchModule;
static BOOL SCAdjusting;
static NSString * const SCTracePath = @"/var/mobile/Media/SugarCane17-steps.txt";

static void SCTrace(NSString *line) {
    static unsigned count = 0;
    if (count++ >= 3000) return;
    NSFileHandle *f = [NSFileHandle fileHandleForWritingAtPath:SCTracePath];
    if (!f) return;
    [f seekToEndOfFile];
    [f writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [f closeFile];
}

static double SCReadSlider(id slider) {
    SEL sel = @selector(value);
    Method m = class_getInstanceMethod([slider class], sel);
    if (!m || method_getNumberOfArguments(m) != 2) return NAN;
    char type[16] = {0};
    method_getReturnType(m, type, sizeof(type));
    if (type[0] == 'f') return ((float (*)(id, SEL))objc_msgSend)(slider, sel);
    if (type[0] == 'd') return ((double (*)(id, SEL))objc_msgSend)(slider, sel);
    return NAN;
}

static BOOL SCWriteSlider(id slider, double value) {
    SEL sels[] = { @selector(setValue:animated:), @selector(setValue:) };
    for (unsigned i = 0; i < 2; i++) {
        SEL sel = sels[i];
        Method m = class_getInstanceMethod([slider class], sel);
        if (!m || method_getNumberOfArguments(m) != (i == 0 ? 4 : 3)) continue;
        char arg[16] = {0}, ret[16] = {0}, flag[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        method_getArgumentType(m, 2, arg, sizeof(arg));
        if (ret[0] != 'v' || (arg[0] != 'f' && arg[0] != 'd')) continue;
        if (i == 0) {
            method_getArgumentType(m, 3, flag, sizeof(flag));
            if (flag[0] != 'B' && flag[0] != 'c') continue;
            if (arg[0] == 'f') ((void (*)(id, SEL, float, BOOL))objc_msgSend)(slider, sel, (float)value, NO);
            else ((void (*)(id, SEL, double, BOOL))objc_msgSend)(slider, sel, value, NO);
        } else {
            if (arg[0] == 'f') ((void (*)(id, SEL, float))objc_msgSend)(slider, sel, (float)value);
            else ((void (*)(id, SEL, double))objc_msgSend)(slider, sel, value);
        }
        return YES;
    }
    return NO;
}

static BOOL SCSliderControl(UIControl *control) {
    return [NSStringFromClass(control.class).lowercaseString containsString:@"slider"] ||
           [control isKindOfClass:UISlider.class];
}

static char SCLastTargetKey;
static void SCQuantize(UIControl *control, UIViewController *module) {
    double raw = SCReadSlider(control);
    if (!isfinite(raw) || raw < 0.0 || raw > 1.0) return;
    double target = round(raw * 20.0) / 20.0;
    if (fabs(target - raw) < 0.00001) return;
    SCAdjusting = YES;
    BOOL changed = SCWriteSlider(control, target);
    SCAdjusting = NO;
    NSNumber *previous = objc_getAssociatedObject(control, &SCLastTargetKey);
    double result = SCReadSlider(control);
    if (!previous || fabs(previous.doubleValue-target) > 0.00001 || !changed || fabs(result-target) > 0.00001) {
        SCTrace([NSString stringWithFormat:@"%@ %@ raw=%.4f target=%.4f result=%.4f setter=%d",
            NSStringFromClass(module.class), NSStringFromClass(control.class), raw, target, result, changed]);
        objc_setAssociatedObject(control, &SCLastTargetKey, @(target), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%group SCSteps
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    UIViewController *previous = SCTouchModule;
    if (event.type == UIEventTypeTouches) {
        for (UITouch *touch in event.allTouches) {
            if (touch.phase == UITouchPhaseCancelled || touch.phase == UITouchPhaseStationary) continue;
            UIViewController *module = SCModule(touch.view);
            if (module) { SCTouchModule = module; break; }
        }
    }
    %orig;
    SCTouchModule = previous;
}
%end

%hook UIControl
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if (SCAdjusting) return;
    UIViewController *module = nil;
    if (SCSliderControl(self) && (SCTouchModule || self.isTracking)) {
        module = SCModule(self);
        if (module && (module == SCTouchModule || self.isTracking)) {
            SCQuantize(self, module);
        }
    }
    %orig;
}
%end
%end

// The device trace identifies the native volume value-change callback.
%group SCVolumeCallback
%hook MRUVolumeViewController
- (void)primarySliderValueDidChange:(id)sender {
    if (SCAdjusting) return;
    if ([sender isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)sender;
        UIViewController *module = SCModule(control);
        if (module == (id)self && (module == SCTouchModule || control.isTracking)) {
            SCQuantize(control, module);
        }
    }
    %orig;
}
%end
%end

static void SCInstallVolumeCallback(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = NSClassFromString(@"MRUVolumeViewController");
    Method m = cls ? class_getInstanceMethod(cls, @selector(primarySliderValueDidChange:)) : NULL;
    if (!m || method_getNumberOfArguments(m) != 3) return;
    char ret[16] = {0}, arg[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    method_getArgumentType(m, 2, arg, sizeof(arg));
    if (ret[0] != 'v' || arg[0] != '@') return;
    %init(SCVolumeCallback);
    installed = YES;
    SCTrace(@"native volume callback installed");
}

static char SCSampleKey;
static void SCSample(UIViewController *module, UIView *slider, BOOL brightness) {
    double raw = SCReadSlider(slider);
    double system = brightness ? UIScreen.mainScreen.brightness : [AVAudioSession sharedInstance].outputVolume;
    NSString *line = [NSString stringWithFormat:@"%@ observed slider=%.4f %@=%.4f",
        brightness ? @"brightness" : @"volume", raw,
        brightness ? @"screen" : @"audioSession", system];
    NSString *previous = objc_getAssociatedObject(module, &SCSampleKey);
    if ([line isEqualToString:previous]) return;
    objc_setAssociatedObject(module, &SCSampleKey, line, OBJC_ASSOCIATION_COPY_NONATOMIC);
    SCTrace(line);
}

static void SCDescribeSlider(UIView *slider) {
    static NSMutableSet *seen;
    if (!seen) seen = [NSMutableSet set];
    NSString *name = NSStringFromClass(slider.class);
    if ([seen containsObject:name]) return;
    [seen addObject:name];
    SCTrace([NSString stringWithFormat:@"slider %@ UIControl=%d value=%.4f", name,
        [slider isKindOfClass:UIControl.class], SCReadSlider(slider)]);
    if ([slider isKindOfClass:UIControl.class]) {
        UIControl *control = (UIControl *)slider;
        for (id target in control.allTargets) {
            SCTrace([NSString stringWithFormat:@"target %@ actions %@", NSStringFromClass([target class]),
                [control actionsForTarget:target forControlEvent:UIControlEventValueChanged]]);
        }
    }
    for (Class c = slider.class; c && c != UIView.class; c = class_getSuperclass(c)) {
        unsigned n = 0;
        Method *methods = class_copyMethodList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            NSString *sel = NSStringFromSelector(method_getName(methods[i]));
            if ([sel.lowercaseString containsString:@"value"] || [sel.lowercaseString containsString:@"tracking"])
                SCTrace([NSString stringWithFormat:@"%@ %@ %s", NSStringFromClass(c), sel, method_getTypeEncoding(methods[i])]);
        }
        free(methods);
    }
}

static void SCRefresh(UIViewController *controller, BOOL brightness) {
    if (!controller.isViewLoaded || !controller.view.window) return;
    UIView *host = controller.view;
    UIView *slider = brightness ? SCFindSlider(host) : SCFindExactSlider(host);
    if (!slider) slider = SCFindSlider(host);
    if (!slider && CGRectGetHeight(host.bounds) > CGRectGetWidth(host.bounds) * 1.15 &&
        CGRectGetWidth(host.bounds) >= 24 && CGRectGetWidth(host.bounds) <= 160) slider = host;
    if (!slider) return;
    SCDescribeSlider(slider);
    SCSample(controller, slider, brightness);
    float value = brightness ? (float)UIScreen.mainScreen.brightness : SCVolume(slider);
    if (!isfinite(value)) return;
    UILabel *label = objc_getAssociatedObject(controller, &SCLabelKey);
    if (!label) {
        label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.userInteractionEnabled = NO;
        label.backgroundColor = UIColor.clearColor;
        label.textColor = UIColor.blackColor;
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.6;
        objc_setAssociatedObject(controller, &SCLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    label.hidden = NO;
    label.alpha = 1.0;
    label.text = [NSString stringWithFormat:@"%ld%%", (long)lroundf(fminf(1.f, fmaxf(0.f, value))*100.f)];
    CGRect rect = [slider convertRect:slider.bounds toView:host];
    CGFloat width = MIN(64.0, CGRectGetWidth(rect)-4.0);
    if (width <= 0) return;
    label.frame = CGRectMake(CGRectGetMidX(rect)-width/2, CGRectGetMidY(rect)-12, width, 24);
    if (label.superview != host) [host addSubview:label];
    [host bringSubviewToFront:label];
}

 // Discover visible module controllers without assuming when their bundles load.
static void SCScan(UIView *view, BOOL inCC, unsigned depth) {
    if (depth > 30 || view.hidden || view.alpha < 0.01) return;
    UIResponder *next = view.nextResponder;
    NSString *vn = NSStringFromClass(view.class).lowercaseString;
    NSString *cn = NSStringFromClass(next.class).lowercaseString;
    BOOL cc = inCC || [vn containsString:@"controlcenter"] || [cn containsString:@"controlcenter"] ||
        [vn hasPrefix:@"ccui"] || [cn hasPrefix:@"ccui"];
    if ([next isKindOfClass:UIViewController.class] && cc) {
        UIViewController *c = (UIViewController *)next;
        if (c.isViewLoaded && c.view == view) {
            BOOL brightness = [cn isEqualToString:@"ccuidisplaymoduleviewcontroller"];
            BOOL volume = [cn isEqualToString:@"mruvolumeviewcontroller"];
            if ((brightness || volume) && ![cn containsString:@"slider"] &&
                view.bounds.size.width >= 24 && view.bounds.size.width <= 220 &&
                view.bounds.size.height > view.bounds.size.width * 1.15) {
                SCRefresh(c, brightness);
            }
        }
    }
    for (UIView *child in [view.subviews copy]) SCScan(child, cc, depth+1);
}
static void SCScanWindows(void) {
    SCInstallVolumeCallback();
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (!w.hidden && w.alpha > 0.01) SCScan(w, NO, 0);
        }
    }
}
%ctor {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 17) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [@"SugarCane17 1.1.0 beta2\n" writeToFile:SCTracePath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        %init(SCSteps);
        // Poll visible hierarchy; module classes may not exist at SpringBoard launch.
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
            SCScanWindows();
        }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
