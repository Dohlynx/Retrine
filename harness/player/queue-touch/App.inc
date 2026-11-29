@interface TouchPlayer : QueuePlayer
@property UILabel *header;
@end

@implementation TouchPlayer
- (id)setQueue:(QueueSnapshot *)queue options:(SPTCommandOptions *)options {
    self.currentQueue = queue;
    NSUInteger slot = [queue.nextTracks indexOfObjectPassingTest:^BOOL(SPTPlayerTrack *track, NSUInteger idx, BOOL *stop) {
        return [track.trackTitle isEqual:@"Song 2"];
    }];
    self.header.text = [NSString stringWithFormat:@"Song 2 at %tu", slot];
    return nil;
}
@end

@interface QueueReportWindow : UIWindow
@end
@implementation QueueReportWindow
- (void)sendEvent:(UIEvent *)event {
    UITouch *touch = event.allTouches.anyObject;
    [super sendEvent:event];
    if (touch && touch.phase == UITouchPhaseBegan && [state.queueRevision isEqual:@"1"] &&
        [NSProcessInfo.processInfo.arguments containsObject:@"-updateOnTouch"]) {
        NSArray *upcoming = player.currentQueue.nextTracks;
        NSArray *next = [upcoming subarrayWithRange:NSMakeRange(1, upcoming.count - 1)];
        player.currentQueue.nextTracks = next;
        [state setValue:next forKey:@"future"];
        state.queueRevision = @"2";
        for (id<SGPlayerStateObserver> observer in observers.allObjects) [observer playerStateDidReport:state];
    }
}
@end
@interface TouchApp : UIResponder <UIApplicationDelegate>
@end

@implementation TouchApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    window = [[QueueReportWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *host = [UIViewController new];
    window.rootViewController = host;
    host.view.backgroundColor = UIColor.blackColor;
    [window makeKeyAndVisible];

    TouchPlayer *service = [TouchPlayer new];
    player = service;
    player.currentQueue = [QueueSnapshot new];
    NSMutableArray *next = [NSMutableArray array];
    for (NSUInteger i = 0; i < 50; i++) {
        NSString *title = [NSString stringWithFormat:@"Song %tu", i];
        QueueTrack *track = song(title, title);
        [track setValue:[NSString stringWithFormat:@"spotify:track:%tu", i] forKey:@"URI"];
        [next addObject:track];
    }
    player.currentQueue.nextTracks = next;
    player.currentQueue.track = song(@"current", @"Current");
    state = [QueueState new];
    state.queueRevision = @"1";
    state.playbackId = @"session";
    [state setValue:player.currentQueue.track forKey:@"track"];
    [state setValue:next forKey:@"future"];

    UIScrollView *outer = [[UICollectionView alloc] initWithFrame:host.view.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    outer.alwaysBounceVertical = YES;
    outer.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [host.view addSubview:outer];
    [outer.panGestureRecognizer addTarget:self action:@selector(pulled:)];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-updateOnTouch"]) {
        // Let the report arrive after hit-testing but before UIKit delivers the grip's touch.
        UITapGestureRecognizer *tap = [UITapGestureRecognizer new];
        tap.delaysTouchesBegan = YES;
        [host.view addGestureRecognizer:tap];
    }
    service.header = [[UILabel alloc] initWithFrame:CGRectMake(24, 64, 240, 48)];
    service.header.accessibilityIdentifier = @"player-header";
    service.header.text = @"Player";
    [outer addSubview:service.header];
    UIViewController *page = SGRPlayerQueuePage();
    [host addChildViewController:page];
    page.view.frame = CGRectInset(outer.bounds, 0, 120);
    [outer addSubview:page.view];
    [page didMoveToParentViewController:host];
    SGRPlayerQueuePageConfigure(page, 66, nil);
    if ([NSProcessInfo.processInfo.arguments containsObject:@"-delayForQueuePan"]) {
        // Exercise a pending scroll before UIKit delivers touches to the control.
        UITableViewController *list = (UITableViewController *)page.childViewControllers.firstObject;
        list.tableView.panGestureRecognizer.delaysTouchesBegan = YES;
    }
    return YES;
}

- (void)pulled:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan && [pan velocityInView:window].y > 0) {
        ((TouchPlayer *)player).header.text = @"Dismissed";
        window.rootViewController.childViewControllers.firstObject.view.hidden = YES;
    }
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(TouchApp.class)); }
}
