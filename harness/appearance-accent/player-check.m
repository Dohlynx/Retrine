// Real UIKit rasterization, animation delegates and presentation layers. Only Spotify's data is doubled.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGPrefs.h"
#import "Core/SGTopController.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Player/Player.h"
#import "../harness-fail.h"
// Exercise the footer's normal image and state setters, including its private stand-in views.
#import "PlayerFooter.m"

NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"harness.artwork";
NSNotificationName const SGRFieldColorDidChangeNotification = @"harness.field";
static UIViewController *front;
BOOL SGRedesignedUI(void) { return YES; }
UIWindow *SGAppWindow(void) { return front.view.window; }
UIViewController *SGTopControllerInWindow(UIWindow *window, NSMutableArray *path, NSMutableArray *presented) { return front; }
SPTPlayerState *SGPlayerState(void) { return nil; }
NSString *SGURIString(id uri) { return nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
UIImage *SGRNowPlayingArtwork(NSString **track, NSString **identity) { return nil; }
@implementation SGRPalette
+ (void)paletteForImage:(UIImage *)image request:(SGRPaletteRequest)request completion:(void (^)(SGRPalette *))completion { HARNESS_FAIL(@"unexpected artwork"); }
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong completion:(void (^)(UIColor *))completion { HARNESS_FAIL(@"unexpected tint"); }
@end

static NSUInteger checks;
static void expect(BOOL ok, NSString *what) { checks++; if (!ok) HARNESS_FAIL(@"%@",what); }
static void expectRGB(NSInteger got, NSInteger wanted, NSString *what) {
    checks++; if (got!=wanted) HARNESS_FAIL(@"%@: got #%06lX, expected #%06lX",what,(long)got,(long)wanted);
}
static UIColor *color(NSInteger rgb) {
    CGFloat c[]={((rgb>>16)&255)/255.0,((rgb>>8)&255)/255.0,(rgb&255)/255.0,1};
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB(); CGColorRef cg=CGColorCreate(space,c);
    UIColor *result=[UIColor colorWithCGColor:cg]; CGColorRelease(cg); CGColorSpaceRelease(space); return result;
}
static NSInteger rgb(UIColor *color) {
    CGFloat r,g,b,a; if (![color getRed:&r green:&g blue:&b alpha:&a]) HARNESS_FAIL(@"not RGB");
    return (lround(r*255)<<16)|(lround(g*255)<<8)|lround(b*255);
}
static UIGraphicsImageRenderer *renderer(void) {
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=1; format.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
    return [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16,16) format:format];
}
static UIImage *rectangle(UIColor *ink) {
    return [renderer() imageWithActions:^(UIGraphicsImageRendererContext *context) { [ink setFill]; UIRectFill(CGRectMake(0,0,16,16)); }];
}
static UIImage *knownIcon(UIColor *ink) {
    return [rectangle(UIColor.whiteColor) imageWithTintColor:ink renderingMode:UIImageRenderingModeAlwaysOriginal];
}
// SpotifyShared's two entry points share a cache. A non-token caller requesting a white
// glyph gets the exact same mask that the intercepted factory used for its own input.
static UIImage *encoreRaster(UIColor *foreground, UIColor *background) {
    static UIImage *white;
    if ([foreground isEqual:UIColor.whiteColor] && [background isEqual:UIColor.clearColor] && white) return white;
    UIImage *image = [renderer() imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [background setFill]; UIRectFill(CGRectMake(0,0,16,16));
        [foreground setFill]; UIRectFill(CGRectMake(0,0,8,16));
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if ([foreground isEqual:UIColor.whiteColor] && [background isEqual:UIColor.clearColor]) white = image;
    return image;
}
@interface UIImage (HarnessEncore)
+ (UIImage *)encore_imageForIcon:(id)icon size:(CGSize)size color:(UIColor *)color;
+ (UIImage *)encore_imageForIcon:(id)icon iconSize:(CGSize)iconSize imageSize:(CGSize)size glyphSize:(NSInteger)glyphSize
                           color:(UIColor *)color backgroundColor:(UIColor *)background offset:(CGPoint)offset;
@end
@implementation UIImage (HarnessEncore)
+ (UIImage *)encore_imageForIcon:(id)icon size:(CGSize)size color:(UIColor *)color {
    return encoreRaster(color, UIColor.clearColor);
}
+ (UIImage *)encore_imageForIcon:(id)icon iconSize:(CGSize)iconSize imageSize:(CGSize)size glyphSize:(NSInteger)glyphSize
                           color:(UIColor *)color backgroundColor:(UIColor *)background offset:(CGPoint)offset {
    return encoreRaster(color, background);
}
@end
typedef void *HarnessEncoreFactory(void *, CGSize, CGSize, uint8_t, void *, void *, CGPoint,
                                   void * __attribute__((swift_context))) __attribute__((swiftcall));
static HarnessEncoreFactory *swiftFactory;
static HarnessEncoreFactory originalSwiftIcon;
static void * __attribute__((swiftcall)) originalSwiftIcon(void *icon, CGSize iconSize, CGSize imageSize, uint8_t glyphSize,
        void *color, void *background, CGPoint offset, void * __attribute__((swift_context)) metatype) {
    HARNESS_CHECK(icon == (__bridge void *)@"shuffle" && glyphSize == 2 && metatype == (__bridge void *)UIImage.class);
    HARNESS_CHECK(CGSizeEqualToSize(iconSize, CGSizeMake(12,13)) && CGSizeEqualToSize(imageSize, CGSizeMake(16,17)));
    HARNESS_CHECK(CGPointEqualToPoint(offset, CGPointMake(1,-1)));
    return (__bridge_retained void *)encoreRaster((__bridge UIColor *)color, (__bridge UIColor *)background);
}
BOOL SGRebindResolvedImport(const char *symbol, void *replacement, void **original) {
    HARNESS_CHECK(strstr(symbol, "UIImageC14Encore_CoreKitE5image4icon"));
    *original = (void *)originalSwiftIcon;
    swiftFactory = replacement;
    return YES;
}
static UIImage *swiftIcon(UIColor *ink, UIColor *background) {
    HARNESS_CHECK(swiftFactory);
    return CFBridgingRelease(swiftFactory((__bridge void *)@"shuffle", CGSizeMake(12,13), CGSizeMake(16,17), 2,
        (__bridge void *)ink, (__bridge void *)background, CGPointMake(1,-1), (__bridge void *)UIImage.class));
}
static UIImage *objcIcon(UIColor *ink) {
    return [UIImage encore_imageForIcon:@"repeat" size:CGSizeMake(16,16) color:ink];
}
static uint32_t pixel(UIImage *image, NSUInteger x) {
    UIImage *drawn=[renderer() imageWithActions:^(UIGraphicsImageRendererContext *context) { [image drawInRect:CGRectMake(0,0,16,16)]; }];
    uint8_t pixels[16*16*4]={0};
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef context=CGBitmapContextCreate(pixels,16,16,8,16*4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context,CGRectMake(0,0,16,16),drawn.CGImage); CGContextRelease(context); CGColorSpaceRelease(space);
    uint8_t *p=pixels+(8*16+x)*4;
    return ((uint32_t)p[0]<<24)|((uint32_t)p[1]<<16)|((uint32_t)p[2]<<8)|p[3];
}
static NSInteger imageRGB(UIImage *image) { return pixel(image,4)>>8; }
@interface ConnectImage : UIImageView
@property (nonatomic,copy) void (^imageChanged)(UIImageView *);
@end
@implementation ConnectImage
- (void)setImage:(UIImage *)image {
    [super setImage:image];
    if (self.imageChanged) self.imageChanged(self);
}
@end
BOOL SGRObserveImage(UIImageView *view, void (^changed)(UIImageView *)) {
    HARNESS_CHECK([view isKindOfClass:ConnectImage.class]);
    ((ConnectImage *)view).imageChanged = changed;
    return YES;
}

// Cover/ink tests inspect the actual airplay and list glyphs. Their center can be a hole,
// so compare the RGB of a fully covered pixel from the final raster.
static NSInteger opaqueGlyphRGB(UIImage *image) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = image.scale;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIImage *drawn = [[[UIGraphicsImageRenderer alloc] initWithSize:image.size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { [image drawAtPoint:CGPointZero]; }];
    CGImageRef cg = drawn.CGImage;
    if (!cg) HARNESS_FAIL(@"missing footer raster");
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes,w,h,8,w*4,space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(context,CGRectMake(0,0,w,h),cg);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    const uint8_t *bytes = pixels.bytes;
    for (size_t i=0; i<w*h*4; i+=4) {
        if (bytes[i+3] == 255) return (bytes[i]<<16) | (bytes[i+1]<<8) | bytes[i+2];
    }
    HARNESS_FAIL(@"no opaque pixel in footer glyph");
}

@interface TestFooter : NSObject
@property (nonatomic,strong) ConnectImage *connect;
@property (nonatomic,strong) SPTEncoreIconView *queue;
@end
@implementation TestFooter
- (instancetype)initInStack:(UIView *)stack color:(UIColor *)active {
    if (!(self=[super init])) return nil;
    _connect = [[ConnectImage alloc] initWithFrame:CGRectMake(0,0,24,24)];
    _queue = [[SPTEncoreIconView alloc] initWithIcon:@"queue"];
    _queue.frame = CGRectMake(0,0,20,20);
    [stack addSubview:_connect];
    [stack addSubview:_queue];
    _connect.image = objcIcon(active);
    _queue.activeForegroundColor = active;
    [_queue setIsActive:YES];
    standInForConnect(_connect);
    standInForQueue(_queue);
    return self;
}
- (void)expectLit:(NSInteger)rgbValue {
    refreshFooterInk();
    for (UIView *view in @[self.connect,self.queue]) {
        SGRGlyphView *glyph = shownStandIn(view);
        expect(SGRAccentImageSource(glyph.image)!=nil,@"lit stand-in retains its token");
        expectRGB(opaqueGlyphRGB(glyph.image),rgbValue,glyph.symbol);
    }
}
- (void)expectRest {
    self.connect.image = rectangle(UIColor.whiteColor);
    [self.queue setIsActive:NO];
    for (UIView *view in @[self.connect,self.queue]) {
        SGRGlyphView *glyph = shownStandIn(view);
        expect(!SGRAccentImageSource(glyph.image) && [glyph.tintColor isEqual:footerRest(glyph)] && glyph.image.isSymbolImage,
               @"unlit stand-in immediately restores its template and backdrop ink");
    }
}
- (void)checkConnectReplacements:(UIColor *)token {
    UIImage *bitmap = rectangle(UIColor.whiteColor);
    UIImage *vector = [UIImage systemImageNamed:@"headphones"];
    UIImage *lit = [vector imageWithTintColor:token renderingMode:UIImageRenderingModeAlwaysOriginal];
    // Catalyst exposes a bitmap for these SF Symbols. Model iOS's vector-only inputs for
    // just the two fixtures, keeping UIKit's drawing, tinting and token identity intact.
    SEL backing = @selector(CGImage);
    Method getter = class_getInstanceMethod(vector.class, backing);
    HARNESS_CHECK(getter && getter == class_getInstanceMethod(lit.class, backing));
    CGImageRef (*original)(UIImage *, SEL) = (void *)method_getImplementation(getter);
    IMP withoutBacking = imp_implementationWithBlock(^CGImageRef(UIImage *image) {
        return (image == vector || image == lit) ? NULL : original(image, backing);
    });
    method_setImplementation(getter, withoutBacking);
    expect(!vector.CGImage && !lit.CGImage && !SGRAccentImageSource(vector) && SGRAccentImageSource(lit),
           @"vector-only fixture includes both unowned and owned symbols");
    NSDictionary *on = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *off = [on mutableCopy];
    off[SGRKeyPlayerMusicIcons] = @NO;
    for (id value in @[bitmap, vector, lit, NSNull.null, bitmap]) {
        UIImage *source = value == NSNull.null ? nil : value;
        self.connect.image = source;
        SGRGlyphView *glyph = shownStandIn(self.connect);
        if (source) {
            expect(glyph.image && [glyph.symbol isEqual:@"airplayaudio"], @"Music icons on shows AirPlay");
            expect(self.connect.image && self.connect.image == objc_getAssociatedObject(self.connect, &kClearKey)
                   && !pixel(self.connect.image, 4), @"source is transparent below AirPlay");
            if (source == lit) expectRGB(opaqueGlyphRGB(glyph.image),0x1ED760,@"owned vector passes its tint to AirPlay");
        } else {
            expect(!glyph.image && !self.connect.image, @"nil clears both images immediately");
        }
        [NSUserDefaults.standardUserDefaults setVolatileDomain:off forName:NSArgumentDomain];
        SGPrefsChanged();
        standInForConnect(self.connect);
        expect(!shownStandIn(self.connect), @"Music icons off removes AirPlay");
        if (source == lit) {
            UIImage *restored = self.connect.image;
            expect(restored.isSymbolImage && SGRAccentImageSource(restored), @"Music icons off restores an owned symbol");
            NSData *(^pixelsOf)(UIImage *) = ^NSData *(UIImage *image) {
                UIImage *drawn = [renderer() imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    [image drawInRect:CGRectMake(0,0,16,16)];
                }];
                return UIImagePNGRepresentation(drawn);
            };
            expect([pixelsOf(restored) isEqual:pixelsOf(lit)], @"restored headphones match the original pixels");
        } else {
            expect(self.connect.image == source, @"Music icons off restores the last source, including nil");
        }
        [NSUserDefaults.standardUserDefaults setVolatileDomain:on forName:NSArgumentDomain];
        SGPrefsChanged();
        standInForConnect(self.connect);
    }
    method_setImplementation(getter, (IMP)original);
    imp_removeBlock(withoutBacking);
}
- (void)expectSpotifyGlyphWithIconsOff:(NSInteger)rgbValue {
    NSDictionary *domain = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSMutableDictionary *off = [domain mutableCopy];
    off[SGRKeyPlayerMusicIcons] = @NO;
    [NSUserDefaults.standardUserDefaults setVolatileDomain:off forName:NSArgumentDomain];
    SGPrefsChanged();
    standInForConnect(self.connect);
    standInForQueue(self.queue);
    expect(!shownStandIn(self.connect) && !shownStandIn(self.queue), @"Music icons off releases both stand-ins");
    expectRGB(imageRGB(self.connect.image),rgbValue,@"stock Connect image follows the cover when shown again");
    expect(SGRAccentIsToken(self.queue.activeForegroundColor),@"queue returns Spotify's active color");
    [NSUserDefaults.standardUserDefaults setVolatileDomain:domain forName:NSArgumentDomain];
    SGPrefsChanged();
    standInForConnect(self.connect);
    standInForQueue(self.queue);
    [self expectLit:rgbValue];
}
@end

static void checkAnimations(CAShapeLayer *shape, NSInteger initial, CFTimeInterval origin) {
    CAKeyframeAnimation *keys=(id)[shape animationForKey:@"lottie.fill"];
    CABasicAnimation *basic=(id)[shape animationForKey:@"lottie.stroke"];
    expect(keys && basic,@"running animations remain installed");
    expectRGB(rgb([UIColor colorWithCGColor:(__bridge CGColorRef)keys.values[0]]),initial,@"running keyframe retains its original color");
    expectRGB(rgb([UIColor colorWithCGColor:(__bridge CGColorRef)keys.values[1]]),0xC3B9B9,@"unowned keyframe stays unchanged");
    expectRGB(rgb([UIColor colorWithCGColor:(__bridge CGColorRef)basic.fromValue]),initial,@"running basic animation is not replaced");
    expect(keys.beginTime==origin && keys.duration==100 && keys.timeOffset==.25 && keys.speed==.75,@"running animation clock is unchanged");
}

@interface AnimationObserver : NSObject <CAAnimationDelegate>
@property (nonatomic,weak) CALayer *layer;
@property (nonatomic,strong) CADisplayLink *link;
@property (nonatomic,copy) void (^changeColors)(void);
@property (nonatomic,copy) void (^finished)(void);
@property (nonatomic) NSUInteger starts,stops,samples;
@property (nonatomic) CGFloat lastRed;
@end
@implementation AnimationObserver
- (void)animationDidStart:(CAAnimation *)animation {
    self.starts++;
    self.link=[CADisplayLink displayLinkWithTarget:self selector:@selector(sample)];
    [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)sample {
    CALayer *presentation=self.layer.presentationLayer;
    if (!presentation.backgroundColor) return;
    CGFloat r,g,b,a; [[UIColor colorWithCGColor:presentation.backgroundColor] getRed:&r green:&g blue:&b alpha:&a];
    if (self.samples) expect(r<=self.lastRed,@"presentation continues fading toward black without a repaint jump");
    self.lastRed=r; self.samples++;
    if (self.changeColors) { void (^change)(void)=self.changeColors; self.changeColors=nil; change(); }
}
- (void)animationDidStop:(CAAnimation *)animation finished:(BOOL)finished {
    self.stops++;
    [self.link invalidate]; self.link=nil;
    expect(finished,@"repainting must not cancel the original animation delegate");
    expect(self.starts==1 && self.stops==1,@"original delegate starts and completes exactly once");
    expect(self.samples>=2,@"presentation continuity observed across real display frames");
    self.finished();
}
@end

// A fresh process launched with Spotify's own accent and Follow the cover on. Typed negative preferences must be in
// place before the tweak constructors (the Kit decides its hooks there), and +load runs before them.
static BOOL stockLaunch(void) { return [NSProcessInfo.processInfo.arguments containsObject:@"stock"]; }
@interface StockLaunchDefaults : NSObject @end
@implementation StockLaunchDefaults
+ (void)load {
    if (!stockLaunch()) return;
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyAccent:@(-1),SGRKeyAccentAuto:@NO,SGRKeyPlayerFollowsCover:@YES} forName:NSArgumentDomain];
    SGPrefsChanged();
}
@end

static void runStockChecks(void) {
    SGRAccentStart();
    expect(!SGRAccentSubstitutionEnabled() && SGRAccentColor()==nil,@"stock launch substitutes no accent");
    expect(SGRPlayerFollowsCover(),@"stock launch input: Follow the cover is on");
    UIColor *stockGreen=[UIColor colorWithRed:30/255.0 green:215/255.0 blue:96/255.0 alpha:1];
    // The same three kinds of control Spotify draws its lit player controls with, once in the player's stack and once outside it.
    Class lottieClass=objc_allocateClassPair(UIView.class,"Lottie.LottieAnimationView",0); objc_registerClassPair(lottieClass);
    NSMutableArray<NSDictionary *> *sets=[NSMutableArray array];
    UIStackView *stack=[[UIStackView alloc] initWithFrame:CGRectMake(0,0,300,200)]; [front.view addSubview:stack];
    UIView *outside=[[UIView alloc] initWithFrame:CGRectMake(0,200,300,200)]; [front.view addSubview:outside];
    TestFooter *footer = [[TestFooter alloc] initInStack:stack color:stockGreen];
    for (UIView *host in @[stack,outside]) {
        UIImageView *icon=[[UIImageView alloc] initWithImage:swiftIcon(stockGreen, UIColor.clearColor)];
        UIView *dot=[UIView new]; dot.backgroundColor=stockGreen;
        UIView *lottie=[[lottieClass alloc] initWithFrame:CGRectMake(0,0,50,50)];
        CAShapeLayer *shape=[CAShapeLayer layer]; [lottie.layer addSublayer:shape]; shape.fillColor=stockGreen.CGColor;
        for (UIView *view in @[icon,dot,lottie]) [host addSubview:view];
        [sets addObject:@{@"icon":icon,@"dot":dot,@"shape":shape}];
    }
    void (^expectAll)(NSDictionary *,NSInteger,NSString *)=^(NSDictionary *set,NSInteger wanted,NSString *where) {
        expectRGB(imageRGB([(UIImageView *)set[@"icon"] image]),wanted,[where stringByAppendingString:@" image"]);
        expectRGB(rgb([(UIView *)set[@"dot"] backgroundColor]),wanted,[where stringByAppendingString:@" background"]);
        expectRGB(rgb([UIColor colorWithCGColor:[(CAShapeLayer *)set[@"shape"] fillColor]]),wanted,[where stringByAppendingString:@" shape"]);
    };
    expectAll(sets[0],0x1ED760,@"stock launch: player control before a cover");
    SGRPlayerSetCoverAccent(color(0xFF00FF));
    SGRPlayerPaintCover(stack);
    expectAll(sets[0],0xFF26FF,@"stock launch with Follow the cover: player control follows the cover");
    [footer expectLit:0xFF26FF];
    [footer expectSpotifyGlyphWithIconsOff:0xFF26FF];
    expectAll(sets[1],0x1ED760,@"stock launch with Follow the cover: control outside the player stays Spotify green");
    SGRPlayerSetCoverAccent(UIColor.grayColor);
    expectAll(sets[0],0x1ED760,@"stock launch: a gray cover gives Spotify green back");
    [footer expectLit:0x1ED760];
    [footer expectSpotifyGlyphWithIconsOff:0x1ED760];
    [footer checkConnectReplacements:stockGreen];
    SGRPlayerSetCoverAccent(color(0xFF00FF));
    footer.connect.image = rectangle(color(0x1ED760));
    SGRGlyphView *sampled = shownStandIn(footer.connect);
    expect(!SGRAccentImageSource(sampled.image), @"Connect never promotes sampled pixels to a token");
    expectRGB(opaqueGlyphRGB(sampled.image), 0x1ED760, @"unowned green can look lit without following the cover");
    [footer expectRest];
    printf("player accent stock launch with Follow: %lu checks passed\n",(unsigned long)checks);
    exit(0);
}

static void runChecks(void) {
    if (stockLaunch()) runStockChecks();
    BOOL automatic=SGFlag(SGRKeyAccentAuto,NO), follow=SGRPlayerFollowsCover();
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyAccentAuto:@(automatic),SGRKeyPlayerFollowsCover:@(follow),SGRKeyAccent:@0xFFFF00} forName:NSArgumentDomain];
    SGPrefsChanged(); SGRAccentStart(); SGRAccentPublishPageColor(front.view,color(0x402020));
    NSInteger first=automatic?0xC3B9B9:0xFFFF00;
    expectRGB(SGRAccentRGB(),first,@"resolved page accent");
    if (!automatic) expect(SGRPlayerAccentLike(color(0xFFFF00)),@"Picked preserves the footer's existing lit-control classification");
    UIStackView *stack=[[UIStackView alloc] initWithFrame:CGRectMake(0,0,300,200)]; [front.view addSubview:stack];
    TestFooter *footer = [[TestFooter alloc] initInStack:stack color:SGRAccentColor()];
    UIImageView *owned=[[UIImageView alloc] initWithImage:knownIcon(SGRAccentColor())];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [stack addSubview:button];
    UIImageView *tintedHalf = [[UIImageView alloc] initWithImage:knownIcon([SGRAccentColor() colorWithAlphaComponent:.5])];
    UIImageView *derived=[[UIImageView alloc] initWithImage:swiftIcon([SGRAccentColor() colorWithAlphaComponent:.5], UIColor.clearColor)];
    UIImage *plainWhite = objcIcon(UIColor.whiteColor);
    expect(!SGRAccentImageSource(plainWhite) && plainWhite == objcIcon(UIColor.whiteColor), @"Encore cache remains unowned");
    UIImage *backgroundIcon = [UIImage encore_imageForIcon:@"repeat" iconSize:CGSizeMake(12,12) imageSize:CGSizeMake(16,16)
        glyphSize:2 color:SGRAccentColor() backgroundColor:UIColor.blueColor offset:CGPointZero];
    UIImageView *composite = [[UIImageView alloc] initWithImage:backgroundIcon];
    expect(!SGRAccentImageSource(backgroundIcon) && !SGRAccentImageSource(swiftIcon(SGRAccentColor(), UIColor.blueColor)),
           @"neither Encore factory owns a nonclear background");
    UIImageView *unowned=[[UIImageView alloc] initWithImage:rectangle(color(first))];
    UIImageView *templateView=[[UIImageView alloc] initWithImage:[knownIcon(SGRAccentColor()) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    templateView.tintColor=UIColor.redColor;
    UIImage *mixed=[renderer() imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [SGRAccentColor() setFill]; UIRectFill(CGRectMake(0,0,8,16));
        CGContextSetRGBFillColor(context.CGContext,0,0,1,1);
        CGContextFillRect(context.CGContext,CGRectMake(8,0,8,16));
    }];
    UIImageView *partial=[[UIImageView alloc] initWithImage:mixed];
    for (UIView *view in @[owned,derived,tintedHalf,unowned,partial,templateView,composite]) [stack addSubview:view];
    Class lottieClass=objc_allocateClassPair(UIView.class,"Lottie.LottieAnimationView",0); objc_registerClassPair(lottieClass);
    UIView *lottie=[[lottieClass alloc] initWithFrame:CGRectMake(0,30,100,100)]; [stack addSubview:lottie];
    CAShapeLayer *shape=[CAShapeLayer layer]; shape.frame=lottie.bounds; [lottie.layer addSublayer:shape];
    shape.fillColor=SGRAccentColor().CGColor;
    CAKeyframeAnimation *keys=[CAKeyframeAnimation animationWithKeyPath:@"fillColor"];
    keys.values=@[(id)color(0x1ED760).CGColor,(id)color(0xC3B9B9).CGColor,(id)UIColor.blackColor.CGColor];
    keys.duration=100; keys.timeOffset=.25; keys.speed=.75; keys.repeatCount=HUGE_VALF;
    [shape addAnimation:keys forKey:@"lottie.fill"];
    CABasicAnimation *basic=[CABasicAnimation animationWithKeyPath:@"strokeColor"];
    basic.fromValue=(id)SGRAccentColor().CGColor; basic.toValue=(id)UIColor.blackColor.CGColor;
    basic.duration=100; basic.repeatCount=HUGE_VALF; [shape addAnimation:basic forKey:@"lottie.stroke"];
    __block CFTimeInterval origin=0;
    AnimationObserver *observer=[AnimationObserver new]; observer.layer=shape;
    CABasicAnimation *finite=[CABasicAnimation animationWithKeyPath:@"backgroundColor"];
    finite.fromValue=(id)SGRAccentColor().CGColor; finite.toValue=(id)UIColor.blackColor.CGColor;
    finite.duration=.5; finite.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    finite.delegate=observer;
    [shape addAnimation:finite forKey:@"delegate"];
    observer.changeColors=^{
        // Core Animation fills an implicit beginTime when it commits, not at addAnimation:.
        origin=[shape animationForKey:@"lottie.fill"].beginTime;
        SGRPlayerSetCoverAccent(color(0xFF00FF));
        SGRPlayerPaintCover(stack);
        SGRPlayerPaintCover(stack); // unchanged repaint must be idempotent, including delegates
        expectRGB(imageRGB(owned.image),follow?0xFF26FF:first,@"complete tint operation follows the cover");
        [button setImage:objcIcon(SGRAccentColor()) forState:UIControlStateSelected];
        button.selected = YES;
        // Check a delivered UIImageView assignment synchronously, before UIKit can lay out the button.
        owned.image = objcIcon(SGRAccentColor());
        expectRGB(imageRGB(owned.image),follow?0xFF26FF:first,@"new image takes its tint immediately in setImage:");
        expectRGB(imageRGB(button.imageView.image),follow?0xFF26FF:first,@"selected button displays the active image");
        expect(pixel(tintedHalf.image,4)==pixel(derived.image,4),@"Encore coverage matches a complete half-alpha tint");
        expect((pixel(derived.image,4)&255)==128,@"derived alpha icon preserves one half opacity");
        expectRGB(imageRGB(unowned.image),first,@"unknown image is left alone");
        checkAnimations(shape,first,origin);
        SGRAccentPublishPageColor(front.view,color(0x00FFFF));
        NSInteger pageB=automatic?0x00FFFF:0xFFFF00;
        dispatch_async(dispatch_get_main_queue(), ^{
            [footer expectLit:follow?0xFF26FF:pageB];
            expectRGB(imageRGB(owned.image),follow?0xFF26FF:pageB,@"owned image follows B or override");
            expect((pixel(derived.image,4)&255)==128,@"global refresh does not multiply derived alpha");
            expectRGB(imageRGB(derived.image),follow?0x801380:(automatic?0x008080:0x808000),
                      @"derived alpha icon follows its token, not only its opacity");
            expectRGB(pixel(partial.image,4)>>8,first,@"partially known renderer keeps its accent-colored half");
            expectRGB(pixel(partial.image,12)>>8,0x0000FF,@"CoreGraphics half of mixed renderer stays blue");
            expect(templateView.image.renderingMode==UIImageRenderingModeAlwaysTemplate && [templateView.tintColor isEqual:UIColor.redColor],
                   @"template image keeps its independent rendering intent and view tint");
            expect(composite.image == backgroundIcon && imageRGB(composite.image) == first && (pixel(composite.image,12)>>8) == 0x0000FF,
                   @"Encore background and foreground keep their original pixels");
            checkAnimations(shape,first,origin);
            CABasicAnimation *next=[CABasicAnimation animationWithKeyPath:@"strokeColor"];
            next.fromValue=(id)SGRAccentColor().CGColor; next.toValue=(id)UIColor.blackColor.CGColor; next.duration=100;
            [shape addAnimation:next forKey:@"natural.repaint"];
            CABasicAnimation *installed=(id)[shape animationForKey:@"natural.repaint"];
            expectRGB(rgb([UIColor colorWithCGColor:(__bridge CGColorRef)installed.fromValue]),follow?0xFF26FF:pageB,@"next natural animation gets current tint");
            if (follow) {
                SGRPlayerSetCoverAccent(UIColor.grayColor);
                [footer expectLit:pageB];
                expectRGB(imageRGB(owned.image),pageB,@"gray cover restores the current page or picked color");
                expect((pixel(derived.image,4)&255)==128,@"gray cover restores Encore's original half opacity");
                SGRPlayerSetCoverAccent(color(0xFF00FF));
            }
            [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyAccentAuto:@NO,SGRKeyPlayerFollowsCover:@(follow),SGRKeyAccent:@0x123456} forName:NSArgumentDomain];
            SGRAccentPreferencesChanged();
            dispatch_async(dispatch_get_main_queue(), ^{
                SGRPlayerSetCoverAccent(UIColor.grayColor);
                [footer expectLit:0x123456];
                [footer expectSpotifyGlyphWithIconsOff:0x123456];
                [footer expectRest];
                expectRGB(imageRGB(owned.image),0x123456,@"grey cover restores current global image tint");
                expect((pixel(derived.image,4)&255)==128,@"restoration preserves derived alpha");
                expectRGB(imageRGB(derived.image),0x091A2B,@"derived icon restores the current picked tint with half alpha");
                expectRGB(rgb([UIColor colorWithCGColor:shape.fillColor]),0x123456,@"grey cover restores current model color");
                checkAnimations(shape,first,origin);
            });
        });
    };
    observer.finished=^{
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyAccentAuto:@NO,SGRKeyPlayerFollowsCover:@(follow),SGRKeyAccent:@(-1)} forName:NSArgumentDomain];
        SGRAccentPreferencesChanged();
        UIColor *offGreen=[UIColor colorWithRed:30/255.0 green:215/255.0 blue:96/255.0 alpha:1];
        UIImageView *offIcon=[[UIImageView alloc] initWithImage:knownIcon(offGreen)];
        UIImageView *offAlpha=[[UIImageView alloc] initWithImage:knownIcon([offGreen colorWithAlphaComponent:.5])];
        expectRGB(imageRGB(offIcon.image),0x1ED760,@"icon created while stock renders stock green");
        expect((pixel(offAlpha.image,4)&255)==128,@"icon derived while stock preserves half opacity");
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGRKeyAccentAuto:@NO,SGRKeyPlayerFollowsCover:@(follow),SGRKeyAccent:@0xFF0000} forName:NSArgumentDomain];
        SGRAccentPreferencesChanged();
        expectRGB(imageRGB(offIcon.image),0xFF0000,@"icon created while stock follows the restored accent");
        expectRGB(imageRGB(offAlpha.image),0x800000,@"icon derived while stock follows the restored accent at half opacity");
        printf("player accent Automatic=%d Follow=%d: %lu checks passed\n",automatic,follow,(unsigned long)checks);
        exit(0);
    };
}
@interface PlayerScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic,strong) UIWindow *window;
@end
@implementation PlayerScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window=[[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    front=[UIViewController new]; self.window.rootViewController=front; [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(),^{ runChecks(); });
}
@end
@interface PlayerApp : UIResponder <UIApplicationDelegate> @end
@implementation PlayerApp @end
int main(int argc,char **argv) {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,120*NSEC_PER_SEC),dispatch_get_main_queue(),^{ HARNESS_FAIL(@"player harness timed out"); });
        return UIApplicationMain(argc,argv,nil,NSStringFromClass(PlayerApp.class));
    }
}
