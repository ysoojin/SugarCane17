#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

static char SCLabelKey, SCTimerKey;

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
    UIView *slider = SCFindSlider(host);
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
    label.text = [NSString stringWithFormat:@"%ld%%", (long)lroundf(fminf(1.f, fmaxf(0.f, value))*100.f)];
    CGRect rect = [slider convertRect:slider.bounds toView:host];
    CGFloat width = MIN(64.0, CGRectGetWidth(rect)-4.0);
    if (width <= 0) return;
    label.frame = CGRectMake(CGRectGetMidX(rect)-width/2, CGRectGetMidY(rect)-12, width, 24);
    if (label.superview != host) [host addSubview:label];
    [host bringSubviewToFront:label];
}

static void SCStart(UIViewController *controller, BOOL brightness) {
    SCRefresh(controller, brightness);
    if (objc_getAssociatedObject(controller, &SCTimerKey)) return;
    __weak UIViewController *weakController = controller;
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
        UIViewController *c = weakController;
        if (!c || !c.isViewLoaded || !c.view.window) {
            [t invalidate];
            if (c) objc_setAssociatedObject(c, &SCTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        SCRefresh(c, brightness);
    }];
    objc_setAssociatedObject(controller, &SCTimerKey, timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

static void SCStop(UIViewController *controller) {
    NSTimer *timer = objc_getAssociatedObject(controller, &SCTimerKey);
    [timer invalidate];
    objc_setAssociatedObject(controller, &SCTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UILabel *label = objc_getAssociatedObject(controller, &SCLabelKey);
    [label removeFromSuperview];
}

%group Brightness
%hook CCUIBrightnessModuleViewController
- (void)viewDidLayoutSubviews { %orig; SCStart((UIViewController *)self, YES); }
- (void)viewDidAppear:(BOOL)animated { %orig; SCStart((UIViewController *)self, YES); }
- (void)viewDidDisappear:(BOOL)animated { %orig; SCStop((UIViewController *)self); }
%end
%end

%group Volume
%hook CCUIVolumeModuleViewController
- (void)viewDidLayoutSubviews { %orig; SCStart((UIViewController *)self, NO); }
- (void)viewDidAppear:(BOOL)animated { %orig; SCStart((UIViewController *)self, NO); }
- (void)viewDidDisappear:(BOOL)animated { %orig; SCStop((UIViewController *)self); }
%end
%end

static void SCInstall(void) {
    static BOOL bright = NO, volume = NO;
    Class b = NSClassFromString(@"CCUIBrightnessModuleViewController");
    Class v = NSClassFromString(@"CCUIVolumeModuleViewController");
    if (!bright && b && [b isSubclassOfClass:UIViewController.class]) { %init(Brightness); bright = YES; }
    if (!volume && v && [v isSubclassOfClass:UIViewController.class]) { %init(Volume); volume = YES; }
    NSLog(@"[SugarCane17] brightness=%d volume=%d", bright, volume);
}

%ctor {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 17) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        SCInstall();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ SCInstall(); });
    });
}
