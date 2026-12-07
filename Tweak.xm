#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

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

static void SCRefresh(UIViewController *controller, BOOL brightness) {
    if (!controller.isViewLoaded || !controller.view.window) return;
    UIView *host = controller.view;
    UIView *slider = brightness ? SCFindSlider(host) : SCFindExactSlider(host);
    if (!slider) slider = SCFindSlider(host);
    if (!slider && CGRectGetHeight(host.bounds) > CGRectGetWidth(host.bounds) * 1.15 &&
        CGRectGetWidth(host.bounds) >= 24 && CGRectGetWidth(host.bounds) <= 160) slider = host;
    if (!slider) return;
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
static NSString *SCPath = @"/var/mobile/Media/SugarCane17-debug.txt";
static NSMutableSet *SCSeen;
static void SCLog(NSString *line) {
    if ([SCSeen containsObject:line] || SCSeen.count >= 250) return;
    [SCSeen addObject:line];
    NSFileHandle *f = [NSFileHandle fileHandleForWritingAtPath:SCPath];
    if (f) {
        [f seekToEndOfFile];
        [f writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        [f closeFile];
    }
}
static void SCViews(UIView *view, unsigned depth) {
    if (depth > 6) return;
    SCLog([NSString stringWithFormat:@"view %@ %.0fx%.0f", NSStringFromClass(view.class), view.bounds.size.width, view.bounds.size.height]);
    for (UIView *child in view.subviews) SCViews(child, depth+1);
}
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
            SCLog([NSString stringWithFormat:@"controller %@ %.0fx%.0f", NSStringFromClass(c.class), view.bounds.size.width, view.bounds.size.height]);
            BOOL brightness = [cn isEqualToString:@"ccuidisplaymoduleviewcontroller"];
            BOOL volume = [cn isEqualToString:@"mruvolumeviewcontroller"];
            if ((brightness || volume) && ![cn containsString:@"slider"] &&
                view.bounds.size.width >= 24 && view.bounds.size.width <= 220 &&
                view.bounds.size.height > view.bounds.size.width * 1.15) {
                SCViews(view, 0);
                SCRefresh(c, brightness);
            }
        }
    }
    for (UIView *child in [view.subviews copy]) SCScan(child, cc, depth+1);
}
static void SCScanWindows(void) {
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
        SCSeen = [NSMutableSet set];
        [@"SugarCane17 beta4\n" writeToFile:SCPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        // Poll visible hierarchy; module classes may not exist at SpringBoard launch.
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
            SCScanWindows();
        }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
