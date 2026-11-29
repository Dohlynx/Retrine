// The repo's GitHub Releases, so a build that is already on someone's phone can tell them a newer one
// exists and show what changed in it. Release Please cuts every release from the commits, so the
// release body is the changelog itself: a "### Features" or "### Fixes" heading over a line per
// commit, each ending in a link to it. One request brings the last hundred releases and the newest
// twenty that count are kept, which is what lets the Updates page show every version between this
// build and the newest one even after a run of betas a release build skips. Betas count only while
// Include betas is on: on by default for a beta build, off for a release. Asked a few seconds after
// Spotify comes up (UpdateNotice.m) and when Mod Settings opens, with a six-hour cache per build, and on demand from the page. Off while
// SGUpdateURL is nil.
#import "Core/SGCore.h"
#import "About.h"

NSString *const SGUpdateURL = @"https://api.github.com/repos/oneulddu/Retrine/releases?per_page=100";
NSString *const SGUpdateCheckedNotification = @"spotifyglass.update.checked.notification";

static NSString *const kChecked = @"spotifyglass.update.checked";
static NSString *const kCheckedBuild = @"spotifyglass.update.checkedBuild";
static NSString *const kReleases = @"spotifyglass.update.releases";
static const NSTimeInterval kInterval = 6 * 60 * 60;
static const NSUInteger kKept = 20;

static NSString *sg_failure;
static BOOL sg_running;

@implementation SGUpdateChange
@end

@implementation SGUpdateRelease
@end

// Semantic versions: the numbers position by position, a missing one counting zero, then a release
// above its own pre-releases ("1.0.0" over "1.0.0-beta.9"), then the pre-release's parts in turn, a
// number by its value and a word by its letters ("beta.10" over "beta.9", "rc.1" over "beta.9").
BOOL SGVersionIsNewer(NSString *candidate, NSString *current) {
    NSRange dashA = [candidate rangeOfString:@"-"], dashB = [current rangeOfString:@"-"];
    NSString *coreA = dashA.location == NSNotFound ? candidate : [candidate substringToIndex:dashA.location];
    NSString *coreB = dashB.location == NSNotFound ? current : [current substringToIndex:dashB.location];
    NSArray<NSString *> *left = [coreA componentsSeparatedByString:@"."], *right = [coreB componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(left.count, right.count); i++) {
        NSInteger a = i < left.count ? left[i].integerValue : 0;
        NSInteger b = i < right.count ? right[i].integerValue : 0;
        if (a != b) return a > b;
    }
    BOOL preA = dashA.location != NSNotFound, preB = dashB.location != NSNotFound;
    if (preA != preB) return !preA;
    if (!preA) return NO;
    NSArray<NSString *> *partsA = [[candidate substringFromIndex:dashA.location + 1] componentsSeparatedByString:@"."];
    NSArray<NSString *> *partsB = [[current substringFromIndex:dashB.location + 1] componentsSeparatedByString:@"."];
    NSCharacterSet *digits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    for (NSUInteger i = 0; i < MIN(partsA.count, partsB.count); i++) {
        NSString *a = partsA[i], *b = partsB[i];
        BOOL numberA = a.length && [a rangeOfCharacterFromSet:digits].location == NSNotFound;
        BOOL numberB = b.length && [b rangeOfCharacterFromSet:digits].location == NSNotFound;
        if (numberA && numberB) {
            if (a.integerValue != b.integerValue) return a.integerValue > b.integerValue;
        } else if (numberA != numberB) {
            return numberB;   // a word ranks above a number
        } else if (![a isEqualToString:b]) {
            return [a compare:b] == NSOrderedDescending;
        }
    }
    return partsA.count > partsB.count;
}

static NSString *stringOr(id value, NSString *fallback) {
    return [value isKindOfClass:NSString.class] ? value : fallback;
}

static NSString *githubLink(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSURL *url = [NSURL URLWithString:value];
    return [url.scheme.lowercaseString isEqual:@"https"] && [url.host.lowercaseString isEqual:@"github.com"] &&
        !url.user && !url.password && (!url.port || [url.port isEqual:@443]) ? url.absoluteString : nil;
}

BOOL SGBuildIsBeta(void) {
    return strchr(SG_VERSION, '-') != NULL;
}

// A build told of betas is offered the newest newer release, beta or not (1.0.0-beta.1, then
// 1.0.0-beta.2, then 1.0.0); one that is not, only releases. Never a lower version than its own.
// The stock marker of a reset turns it off on a beta build too, as it does every switch.
BOOL SGUpdateIncludesBetas(void) {
    return SGFlag(SGKeyUpdateBetas, SGBuildIsBeta());
}

#pragma mark - the changelog out of the release's markdown

// "[the text](https://…)" is left as its text, and what release-please writes around a scope --
// "**player:** …" -- loses its stars. Nothing else in a body of its is markup.
static NSString *plainText(NSString *markdown) {
    static NSRegularExpression *link;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        link = [NSRegularExpression regularExpressionWithPattern:@"\\[([^\\]]*)\\]\\([^)]*\\)" options:0 error:NULL];
    });
    NSString *text = [link stringByReplacingMatchesInString:markdown options:0
                                                      range:NSMakeRange(0, markdown.length) withTemplate:@"$1"];
    text = [text stringByReplacingOccurrencesOfString:@"**" withString:@""];
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// The commit a line ends with -- " ([4b63f35](https://github.com/…/commit/4b63f35…))" -- taken off the
// text and kept as the line's link. A line written by hand has none and keeps all of itself.
static NSString *takeCommitURL(NSString **line) {
    static NSRegularExpression *trailer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        trailer = [NSRegularExpression regularExpressionWithPattern:@"\\s*\\(\\[[0-9a-f]{6,}\\]\\(([^)]+)\\)\\)\\s*$" options:0 error:NULL];
    });
    NSString *text = *line;
    NSTextCheckingResult *match = [trailer firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match) return nil;
    *line = [text substringToIndex:match.range.location];
    return githubLink([text substringWithRange:[match rangeAtIndex:1]]);
}

// A release body into its lines: "### Features" names what follows, "* …" is a line of it, and a
// line that wraps onto the next one is joined back together. Anything else -- the "## [0.19.0](…)"
// heading release-please leads with, blank lines -- is dropped, the version being known already.
static NSArray<SGUpdateChange *> *changesIn(NSString *body) {
    NSMutableArray<SGUpdateChange *> *changes = [NSMutableArray array];
    NSString *kind = SGL(@"settings.mod.update.changes.header", @"Changes");
    SGUpdateChange *open = nil;
    for (NSString *raw in [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([line hasPrefix:@"###"]) {
            kind = plainText([line stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]]);
            open = nil;
        } else if ([line hasPrefix:@"* "] || [line hasPrefix:@"- "]) {
            NSString *text = [line substringFromIndex:2];
            NSString *url = takeCommitURL(&text);
            text = plainText(text);
            if (!text.length) { open = nil; continue; }
            open = [SGUpdateChange new];
            open.kind = kind;
            open.text = text;
            open.url = url;
            [changes addObject:open];
        } else if (line.length && ![line hasPrefix:@"#"] && open) {
            // A line too long for one, wrapped by whoever edited the release by hand.
            NSString *text = line;
            NSString *url = takeCommitURL(&text);
            open.text = [open.text stringByAppendingFormat:@" %@", plainText(text)];
            if (url) open.url = url;
        } else {
            open = nil;
        }
    }
    return changes;
}

// The commits are written in Korean, so Release Please's notes are too. Under a line of kEnglishNotes a release
// carries the same notes in English, added by hand (AGENTS.md, Releases): the Korean screens read what is above it,
// every other language what is below. A release without them reads its Korean in every language.
static NSString *const kEnglishNotes = @"<!-- en -->";

NSArray<SGUpdateChange *> *SGUpdateChangesIn(NSString *body) {
    NSRange marker = [body rangeOfString:kEnglishNotes];
    if (marker.location == NSNotFound) return changesIn(body);
    NSArray<SGUpdateChange *> *korean = changesIn([body substringToIndex:marker.location]);
    if ([SGLanguage() isEqualToString:@"ko"]) return korean;
    NSArray<SGUpdateChange *> *english = changesIn([body substringFromIndex:NSMaxRange(marker)]);
    return english.count ? english : korean;
}

#pragma mark - what the last check left

// The defaults outlive an IPA installed over the same bundle id, so a release build can find what a
// beta stored before it, and Include betas can go off after a check. Pre-releases are dropped here as
// well as at the check, by GitHub's mark or, for a list stored before the mark was, by the "-" in the
// version.
static NSString *eligibleVersion(id entry, BOOL betas) {
    if (![entry isKindOfClass:NSDictionary.class]) return nil;
    NSString *version = stringOr(entry[@"version"], nil);
    if (!version.length) return nil;
    if (!betas && ([entry[@"prerelease"] boolValue] || [version containsString:@"-"])) return nil;
    return version;
}

NSArray<SGUpdateRelease *> *SGUpdateReleases(void) {
    NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:kReleases];
    NSMutableArray<SGUpdateRelease *> *releases = [NSMutableArray array];
    BOOL betas = SGUpdateIncludesBetas();
    for (id entry in stored) {
        NSString *version = eligibleVersion(entry, betas);
        if (!version) continue;
        BOOL prerelease = [entry[@"prerelease"] boolValue] || [version containsString:@"-"];
        SGUpdateRelease *release = [SGUpdateRelease new];
        release.version = version;
        release.prerelease = prerelease;
        release.date = stringOr(entry[@"date"], @"");
        release.url = githubLink(entry[@"url"]);
        release.changes = SGUpdateChangesIn(stringOr(entry[@"notes"], @""));
        [releases addObject:release];
    }
    return releases;
}

SGUpdateRelease *SGUpdateNewestRelease(void) {
    return SGUpdateReleases().firstObject;
}

BOOL SGUpdateIsNewer(NSString *version) {
    return version.length && SGVersionIsNewer(version, @(SG_VERSION));
}

BOOL SGUpdateChecked(void) {
    return [NSUserDefaults.standardUserDefaults doubleForKey:kChecked] > 0;
}

NSString *SGUpdateVersion(void) {
    BOOL betas = SGUpdateIncludesBetas();
    for (id entry in [NSUserDefaults.standardUserDefaults arrayForKey:kReleases]) {
        NSString *version = eligibleVersion(entry, betas);
        if (version) return SGUpdateIsNewer(version) ? version : nil;
    }
    return nil;
}

// What the Updates row shows on the right; the page's own ticker reads it while the page is open,
// so the async check lands in the cell without anything having to be told about it.
NSString *SGUpdateStatus(void) {
    if (!SGUpdateURL) return @"off";
    if (sg_running) return SGL(@"settings.mod.update.status.checking", @"checking…");
    if (sg_failure) return sg_failure;
    NSString *latest = SGUpdateVersion();
    if (latest) return [latest stringByAppendingString:SGL(@"settings.mod.update.status.is_out", @" is out")];
    if (SGUpdateChecked()) return SGL(@"settings.mod.update.status.up_to_date", @"up to date");
    return SGL(@"settings.mod.update.status.not_checked", @"not checked");
}

#pragma mark - the check

// Drafts never count, and pre-releases only while Include betas is on. GitHub answers newest first;
// the sort keeps that true whatever order a hand-made release lands in. A reply with nothing that counts
// -- betas left out while every release is a beta -- is an empty list, which reads as up to date; only a
// reply that is not a list of releases is nil.
NSArray<NSDictionary *> *SGUpdateReleasesFrom(NSData *data) {
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![json isKindOfClass:NSArray.class]) return nil;
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    BOOL betas = SGUpdateIncludesBetas();
    for (id item in (NSArray *)json) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *release = item;
        NSString *tag = stringOr(release[@"tag_name"], nil);
        if (!tag.length || [release[@"draft"] boolValue]) continue;
        // A beta tag published without GitHub's mark is still a beta.
        BOOL prerelease = [release[@"prerelease"] boolValue] || [tag containsString:@"-"];
        if (prerelease && !betas) continue;
        [entries addObject:@{
            @"version": [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag,
            @"notes": stringOr(release[@"body"], @""),
            @"date": stringOr(release[@"published_at"], @""),
            @"url": githubLink(release[@"html_url"]) ?: @"",
            @"prerelease": @(prerelease),
        }];
    }
    [entries sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        if (SGVersionIsNewer(a[@"version"], b[@"version"])) return NSOrderedAscending;
        return SGVersionIsNewer(b[@"version"], a[@"version"]) ? NSOrderedDescending : NSOrderedSame;
    }];
    return entries.count > kKept ? [entries subarrayWithRange:NSMakeRange(0, kKept)] : entries;
}

static void ask(NSString *url, NSData *body, void (^done)(NSArray<NSDictionary *> *releases, NSInteger status, NSError *error)) {
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 10;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:10];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    if (body) {
        request.HTTPMethod = @"POST";
        request.HTTPBody = body;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        done(status == 200 ? SGUpdateReleasesFrom(data) : nil, status, error);
    }];
    [task resume];
    [session finishTasksAndInvalidate];
}

BOOL SGCheckForUpdate(BOOL force) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSTimeInterval last = [store doubleForKey:kChecked];
    if (sg_running) return YES;
    if (!SGUpdateURL) return NO;
    if (!force && last > 0 && NSDate.date.timeIntervalSince1970 - last < kInterval &&
        [[store stringForKey:kCheckedBuild] isEqualToString:@(SG_VERSION)]) return NO;

    // Consume the build-change bypass even if this request fails. kChecked still dates the last success.
    [store setObject:@(SG_VERSION) forKey:kCheckedBuild];
    sg_running = YES;
    sg_failure = nil;
    void (^finish)(NSArray<NSDictionary *> *, NSInteger, NSError *) = ^(NSArray<NSDictionary *> *releases, NSInteger status, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_running = NO;
            if (!releases) {
                // Unauthenticated GitHub allows sixty requests an hour per address; a phone behind a
                // carrier NAT can be told to wait, and that is worth reading apart from a dead network.
                sg_failure = status == 403 || status == 429 ? SGL(@"settings.mod.update.status.rate_limited", @"asked too often") : SGL(@"settings.mod.update.status.failed", @"check failed");
                SGLog(@"update check failed: HTTP %ld, %@", (long)status,
                      error.localizedDescription ?: @"no release in the reply");
            } else {
                [store setObject:releases forKey:kReleases];
                [store setDouble:NSDate.date.timeIntervalSince1970 forKey:kChecked];
                SGLog(@"update check: the newest is %@, this build is %s", releases.firstObject[@"version"] ?: @"none for this build", SG_VERSION);
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGUpdateCheckedNotification object:nil];
        });
    };
    ask(SGUpdateURL, nil, finish);
    return YES;
}
