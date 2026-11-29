#import "App/About/About.h"
#import "Core/SGPrefs.h"
#import "../harness-fail.h"

// Replaces the argument domain, so the launch line's own settings (the language) are carried into it.
static void stored(NSArray *releases, BOOL betas) {
    static NSDictionary *launch;
    if (!launch) launch = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain] ?: @{};
    NSMutableDictionary *domain = [launch mutableCopy];
    [domain addEntriesFromDictionary:@{
        @"spotifyglass.update.releases": releases,
        @"spotifyglass.update.checked": @1,
        SGKeyUpdateBetas: @(betas),
    }];
    [NSUserDefaults.standardUserDefaults setVolatileDomain:domain forName:NSArgumentDomain];
    SGPrefsChanged();
}

int main(void) {
    @autoreleasepool {
        NSArray *releases = @[
            @"not a release",
            @{},
            @{@"version": @"3.0.0", @"prerelease": @YES, @"notes": @"### Features\n* Preview"},
            @{@"version": @"2.5.0-beta.1", @"notes": @"### Features\n* Unmarked beta"},
            @{@"version": @"2.0.0", @"prerelease": @NO, @"notes": @"### Fixes\n* Stable"},
        ];
        stored(releases, NO);
        HARNESS_CHECK([SGUpdateVersion() isEqualToString:@"2.0.0"]);
        stored(releases, YES);
        HARNESS_CHECK([SGUpdateVersion() isEqualToString:@"3.0.0"]);
        stored(@[@{@"version": @"0.9.0", @"notes": @"### Fixes\n* Old"}], YES);
        HARNESS_CHECK(SGUpdateVersion() == nil);
        stored(@[], NO);
        HARNESS_CHECK(SGUpdateVersion() == nil);
        stored(@[@{@"version":@"2", @"url":@"https://github.com.example/test",
                   @"notes":@"* Bad ([abcdef](tel:123))\n* Good ([123abc](https://github.com/owner/repo/commit/123abc))"}], NO);
        SGUpdateRelease *release = SGUpdateNewestRelease();
        HARNESS_CHECK(!release.url && !release.changes.firstObject.url);
        HARNESS_CHECK([release.changes.lastObject.url isEqual:@"https://github.com/owner/repo/commit/123abc"]);
        NSData *tags = [@"[{\"tag_name\":\"v1.0\"},{\"tag_name\":\"v2\"},{\"tag_name\":\"v1.0.0\"}]" dataUsingEncoding:NSUTF8StringEncoding];
        NSArray *versions = [SGUpdateReleasesFrom(tags) valueForKey:@"version"];
        HARNESS_CHECK(([versions isEqual:@[@"2", @"1.0", @"1.0.0"]]));

        // Korean screens read the notes above the English marker, every other language the English below it.
        BOOL korean = [NSProcessInfo.processInfo.arguments containsObject:@"ko"];
        NSString *commit = @" ([abc1234](https://github.com/owner/repo/commit/abc1234))";
        NSString *both = [NSString stringWithFormat:@"## [2.0.0](https://github.com/owner/repo/compare/v1...v2)\n\n### Fixes\n\n"
                          @"* 가사 수정%@\n\n<!-- en -->\n**English**\n\n### Fixes\n\n* Lyrics fix%@\n", commit, commit];
        NSArray<SGUpdateChange *> *changes = SGUpdateChangesIn(both);
        HARNESS_CHECK(changes.count == 1 && [changes.firstObject.kind isEqual:@"Fixes"] &&
                      [changes.firstObject.url isEqual:@"https://github.com/owner/repo/commit/abc1234"]);
        HARNESS_CHECK([changes.firstObject.text isEqual:korean ? @"가사 수정" : @"Lyrics fix"]);
        changes = SGUpdateChangesIn(@"### Fixes\n* 가사 수정\n");
        HARNESS_CHECK(changes.count == 1 && [changes.firstObject.text isEqual:@"가사 수정"]);
        changes = SGUpdateChangesIn(@"### Fixes\n* 가사 수정\n\n<!-- en -->\n");
        HARNESS_CHECK(changes.count == 1 && [changes.firstObject.text isEqual:@"가사 수정"]);
        NSLog(@"[harness] offline update selection PASS");
    }
    return 0;
}
