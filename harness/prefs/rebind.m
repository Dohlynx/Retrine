// Run the production installer against dyld and hooker boundaries, without patching host code.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import "Core/SGAudioInline.h"
#import "../harness-fail.h"

static const char *hookerPath;
static int refused;
static SGInlineHook *activeHooks, *enteringHook;
static NSString *bundlePath;
static void targetStop(void) {}
static void targetDispose(void) {}
static void targetStart(void) {}
static OSStatus replacement(void) {
    typedef OSStatus (*Original)(void);
    SG_AUDIO_INLINE_ORIGINAL(original, enteringHook, Original);
    return original();
}
static OSStatus trampoline(void) { return 73; }
static void *targets[] = {(void *)targetStop, (void *)targetDispose, (void *)targetStart};
static struct {
    struct mach_header_64 header;
    struct segment_command_64 text;
} spotify = {
    .header = {.magic = MH_MAGIC_64, .ncmds = 1},
    .text = {.cmd = LC_SEGMENT_64, .cmdsize = sizeof(struct segment_command_64), .segname = SEG_TEXT},
}, container = {
    .header = {.magic = MH_MAGIC_64, .ncmds = 1},
    .text = {.cmd = LC_SEGMENT_64, .cmdsize = sizeof(struct segment_command_64), .segname = SEG_TEXT},
};

static void fakeHook(void *function, void *replace, void **original) {
    for (int i = 0; i < 3; i++) {
        if (function != targets[i] || refused == i) continue;
        enteringHook = &activeHooks[i];
        // A framework thread reaches patched code before ElleKit publishes its out parameter.
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            HARNESS_CHECK(((OSStatus (*)(void))replace)() == kAudioUnitErr_CannotDoInCurrentContext);
            dispatch_semaphore_signal(finished);
        });
        HARNESS_CHECK(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC)) == 0);
        *original = (void *)trampoline;
        // Even the hooker's private write is not a publication to callers until installation returns.
        HARNESS_CHECK(((OSStatus (*)(void))replace)() == kAudioUnitErr_CannotDoInCurrentContext);
    }
}
static void *fakeOpen(const char *path, int flags) { return NULL; }
static void *fakeSymbol(void *handle, const char *name) {
    return hookerPath ? (void *)fakeHook : NULL;
}
static int fakeAddress(const void *address, Dl_info *info) {
    info->dli_fname = hookerPath;
    return 1;
}
static uint32_t fakeCount(void) { return 2; }
static const char *fakeName(uint32_t index) {
    return index == 0 ? "/Applications/LiveContainer" : "/var/mobile/Containers/Spotify";
}
static const struct mach_header *fakeHeader(uint32_t index) {
    return (const struct mach_header *)(index == 0 ? &container.header : &spotify.header);
}
static uint8_t *fakeSegment(const struct mach_header_64 *header, const char *name, unsigned long *size) {
    *size = 0x100;
    return (uint8_t *)(uintptr_t)(header == &spotify.header ? 0x2000 : 0x1000);
}
@interface RebindBundle : NSObject
+ (instancetype)mainBundle;
@property(nonatomic, readonly) NSString *bundlePath;
@property(nonatomic, readonly) NSDictionary *infoDictionary;
@end
@implementation RebindBundle
+ (instancetype)mainBundle { static RebindBundle *bundle; if (!bundle) bundle = [self new]; return bundle; }
- (NSString *)bundlePath { return bundlePath ?: NSBundle.mainBundle.bundlePath; }
- (NSDictionary *)infoDictionary { return NSBundle.mainBundle.infoDictionary; }
@end
// Exercise a protection refusal without writing to an inaccessible page in the test.
static BOOL refuseProtection;
static NSUInteger protectionAttempts;
static kern_return_t checkProtect(vm_map_t task, vm_address_t address, vm_size_t size, boolean_t maximum, vm_prot_t protection) {
    protectionAttempts++;
    if (refuseProtection) return KERN_PROTECTION_FAILURE;
    return vm_protect(task, address, size, maximum, protection);
}
#define vm_protect checkProtect
#define NSBundle RebindBundle
#define dlopen fakeOpen
#define dlsym fakeSymbol
#define dladdr fakeAddress
#define _dyld_image_count fakeCount
#define _dyld_get_image_name fakeName
#define _dyld_get_image_header fakeHeader
#define getsegmentdata fakeSegment
#import "../../tweak/Sources/Core/SGRebind.m"

// A chained __got has no name in the indirect symbol table. Only the resolved export in
// an explicitly stripped slot may be selected, and the old name-only installer stays inert.
static void checkStrippedImport(void) {
    typedef struct {
        struct mach_header_64 header;
        struct segment_command_64 linkedit, data;
        struct section_64 got;
        struct symtab_command symbols;
        struct dysymtab_command dysym;
        uint32_t indices[3];
        void *pointers[3];
    } Image;
    vm_address_t page = 0;
    HARNESS_CHECK(vm_allocate(mach_task_self(), &page, vm_page_size, VM_FLAGS_ANYWHERE) == KERN_SUCCESS);
    Image *image = (Image *)page;
    image->header.ncmds = 4;
    image->header.cputype = CPU_TYPE_ARM64;
    image->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    image->linkedit = (struct segment_command_64){.cmd=LC_SEGMENT_64, .cmdsize=sizeof(image->linkedit), .segname=SEG_LINKEDIT};
    image->data = (struct segment_command_64){.cmd=LC_SEGMENT_64, .cmdsize=sizeof(image->data)+sizeof(image->got),
        .segname=SEG_DATA, .nsects=1};
    image->got = (struct section_64){.sectname="__got", .flags=S_NON_LAZY_SYMBOL_POINTERS,
        .addr=offsetof(Image,pointers), .size=sizeof(image->pointers)};
    image->symbols = (struct symtab_command){.cmd=LC_SYMTAB,.cmdsize=sizeof(image->symbols)};
    image->dysym = (struct dysymtab_command){.cmd=LC_DYSYMTAB,.cmdsize=sizeof(image->dysym),
        .indirectsymoff=offsetof(Image,indices),.nindirectsyms=3};
    image->indices[0] = image->indices[1] = INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS;
    image->indices[2] = INDIRECT_SYMBOL_LOCAL;
    image->pointers[0] = image->pointers[2] = targetStart;
    image->pointers[1] = targetStop;
    void *previous = NULL;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, NULL));
    image->header.cpusubtype = CPU_SUBTYPE_ARM64E;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    image->header.cpusubtype = CPU_SUBTYPE_ARM64_ALL;
    strcpy(image->got.sectname, "__auth_got");
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    strcpy(image->got.sectname, "__got");
    strcpy(image->data.segname, "__AUTH_CONST");
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    strcpy(image->data.segname, "__DATA_CONST");
    // An unresolved chained bind must never be read as the call-through or written over.
    image->pointers[0] = (void *)(UINT64_C(1) << 63 | 17);
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(!previous && !protectionAttempts);
    image->pointers[0] = targetStart;
    refuseProtection = YES;
    HARNESS_CHECK(!rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(!previous && image->pointers[0] == targetStart && protectionAttempts > 0);
    refuseProtection = NO;
    HARNESS_CHECK(rebindImage(&image->header, page, "icon", replacement, &previous, NULL, targetStart));
    HARNESS_CHECK(previous == targetStart && image->pointers[0] == replacement);
    HARNESS_CHECK(image->pointers[1] == targetStop && image->pointers[2] == targetStart);
    vm_address_t region = page;
    vm_size_t length = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t infoCount = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    HARNESS_CHECK(vm_region_64(mach_task_self(), &region, &length, VM_REGION_BASIC_INFO_64,
                              (vm_region_info_t)&info, &infoCount, &object) == KERN_SUCCESS);
    if (object != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), object);
    HARNESS_CHECK(region <= page && page < region + length && info.protection == VM_PROT_READ);
    HARNESS_CHECK(vm_deallocate(mach_task_self(), page, vm_page_size) == KERN_SUCCESS);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 3);
        checkStrippedImport();
        NSString *kind = @(argv[1]);
        refused = atoi(argv[2]);
        BOOL alias = [kind isEqualToString:@"bundle-alias"];
        if (alias) bundlePath = @"/private/var/containers/Bundle/Application/app/Spotify.app";
        NSString *path = [kind isEqualToString:@"bundle"]
            ? [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/CydiaSubstrate.framework/CydiaSubstrate"]
            : alias ? @"/var/containers/Bundle/Application/app/Spotify.app/Frameworks/CydiaSubstrate.framework/CydiaSubstrate"
            : [kind isEqualToString:@"container"] ? @"/private/var/mobile/Containers/Data/Application/app/libsubstrate.dylib"
            : [kind isEqualToString:@"roothide"] ? @"/var/containers/Bundle/Application/.jbroot-test/usr/lib/libellekit.dylib"
            : @"/var/jb/usr/lib/libellekit.dylib";
        hookerPath = [kind isEqualToString:@"none"] ? NULL : path.UTF8String;
        BOOL jailbroken = [kind isEqualToString:@"jailbreak"] || [kind isEqualToString:@"roothide"];
        HARNESS_CHECK(SGJailbroken() == jailbroken);
        void *originals[3] = {NULL, NULL, NULL};
        SGInlineHook hooks[] = {
            {.function = targets[0], .replacement = (void *)replacement, .original = &originals[0]},
            {.function = targets[1], .replacement = (void *)replacement, .original = &originals[1]},
            {.function = targets[2], .replacement = (void *)replacement, .original = &originals[2]},
        };
        activeHooks = hooks;
        BOOL installed = SGHookFunctionsInline(hooks, 3);
        HARNESS_CHECK(installed == (jailbroken && refused == -1));
        if (installed) {
            HARNESS_CHECK(replacement() == 73);
            HARNESS_CHECK(originals[0] && originals[1] && originals[2]);
            HARNESS_CHECK(SGCalledFromMainExecutable((void *)0x2000));
            HARNESS_CHECK(SGCalledFromMainExecutable((void *)0x20ff));
            HARNESS_CHECK(!SGCalledFromMainExecutable((void *)0x2100));
            HARNESS_CHECK(!SGCalledFromMainExecutable((void *)0x1000));
        } else if (!jailbroken) {
            HARNESS_CHECK(!originals[0] && !originals[1] && !originals[2]);
        } else {
            // No later lifecycle entry can be installed after one was refused.
            for (int i = refused; i < 3; i++) HARNESS_CHECK(!originals[i]);
        }
        puts("inline hook selection: ok");
    }
    return 0;
}
