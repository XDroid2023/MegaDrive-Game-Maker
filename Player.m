#import <Cocoa/Cocoa.h>
#import <AVFoundation/AVFoundation.h>
#include "libretro.h"

static NSWindow *window;
static AVAudioEngine *engine;
static AVAudioPlayerNode *speaker;
static AVAudioFormat *format;
static NSString *savePath;
static const char *systemDir;
static unsigned buttons, frames;
static BOOL loaded, rgb565;
static uint32_t source[1024*576], pixels[2048*1152];
enum { HDWidth=1280, HDHeight=720, PictureWidth=960, Margin=(HDWidth-PictureWidth)/2 };
static uint32_t hd[HDHeight][HDWidth];
static unsigned sourceWidth, sourceHeight;
static size_t outputWidth, outputHeight;
static int64_t queued;
static NSArray<NSString *> *codes;
static BOOL cheatsEnabled;
static NSMenuItem *cheatSwitch;
static NSMenuItem *audioSwitch;
static BOOL hdAudio, audioChanged;
static const char *requestedFM;

static void toggleAudioMode(void) {
    hdAudio = !hdAudio;
    audioChanged = YES;
    audioSwitch.state = hdAudio ? NSControlStateValueOn : NSControlStateValueOff;
}

static NSArray<NSString *> *parseCodes(NSString *text) {
    NSMutableOrderedSet *result = [NSMutableOrderedSet orderedSet];
    NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"\r\n+ ,\t"];
    NSString *pattern = @"^([ABCDEFGHJKLMNPRSTVWXYZ0-9]{4}-[ABCDEFGHJKLMNPRSTVWXYZ0-9]{4}|[A-F0-9]{6}:[A-F0-9]{4})$";
    for (NSString *code in [text.uppercaseString componentsSeparatedByCharactersInSet:separators]) {
        if (!code.length) continue;
        if ([code rangeOfString:pattern options:NSRegularExpressionSearch].location == NSNotFound) return nil;
        [result addObject:code];
        if (result.count > 100) return nil;
    }
    return result.array;
}

static void applyCodes(void) {
    retro_cheat_reset();
    if (cheatsEnabled) {
        unsigned i=0;
        for (NSString *code in codes) retro_cheat_set(i++,true,code.UTF8String);
    }
    cheatSwitch.state = cheatsEnabled ? NSControlStateValueOn : NSControlStateValueOff;
}

static bool environment(unsigned cmd, void *data) {
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *(const char **)data = systemDir;
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            rgb565 = *(unsigned *)data == RETRO_PIXEL_FORMAT_RGB565;
            return rgb565;
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            struct retro_variable *option = data;
            option->value = NULL;
            if (!option->key || strcmp(option->key, "genesis_plus_gx_ym2612")) return false;
            requestedFM = hdAudio ? "mame (enhanced ym3438)" : "mame (ym2612)";
            option->value = requestedFM;
            return true;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *(bool *)data = audioChanged;
            audioChanged = NO;
            return true;
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *(bool *)data = true;
            return true;
        default: return false;
    }
}

// Scale2x keeps flat areas sharp and follows matching edges around each pixel.
static void scale2x(unsigned w, unsigned h) {
    for (unsigned y=0; y<h; y++) {
        const uint32_t *row = source + y*w;
        const uint32_t *above = y ? row-w : row;
        const uint32_t *below = y+1<h ? row+w : row;
        uint32_t *top = pixels + 4*y*w;
        uint32_t *bottom = top + 2*w;
        for (unsigned x=0; x<w; x++) {
            uint32_t center=row[x], up=above[x], down=below[x];
            uint32_t left=x ? row[x-1] : center;
            uint32_t right=x+1<w ? row[x+1] : center;
            bool edge = up!=down && left!=right;
            top[2*x]      = edge && left==up    ? up   : center;
            top[2*x+1]    = edge && right==up   ? up   : center;
            bottom[2*x]   = edge && left==down  ? down : center;
            bottom[2*x+1] = edge && right==down ? down : center;
        }
    }
}

static void video(const void *data, unsigned w, unsigned h, size_t pitch) {
    if (!data || !w || !h || w>1024 || h>576) return;
    for (unsigned y=0; y<h; y++) {
        const uint16_t *row = (const uint16_t *)((const char *)data+y*pitch);
        for (unsigned x=0; x<w; x++) {
            unsigned v=row[x];
            source[y*w+x] = ((v >> (rgb565?11:10) & 31)*255/31 << 16)
                | ((v >> 5 & (rgb565?63:31))*255/(rgb565?63:31) << 8)
                | (v & 31)*255/31;
        }
    }
    scale2x(w,h);
    // Center the 4:3 picture, leaving the zero-initialized side columns black.
    unsigned columns[PictureWidth];
    for (unsigned x=0; x<PictureWidth; x++) columns[x]=(2*x+1)*w/PictureWidth;
    for (unsigned y=0; y<HDHeight; y++) {
        const uint32_t *row=pixels+((2*y+1)*h/HDHeight)*2*w;
        for (unsigned x=0; x<PictureWidth; x++) hd[y][Margin+x]=row[columns[x]];
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(hd,HDWidth,HDHeight,8,sizeof(hd[0]),space,
        kCGImageAlphaNoneSkipFirst|kCGBitmapByteOrder32Little);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    frames++;
    if (window) {
        window.contentView.layer.contents = (__bridge id)image;
    } else {
        sourceWidth=w;
        sourceHeight=h;
        outputWidth=CGImageGetWidth(image);
        outputHeight=CGImageGetHeight(image);
    }
    CGImageRelease(image);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
}

static size_t audio(const int16_t *samples, size_t count) {
    if (!engine.running || !count) return count;
    AVAudioTime *render = speaker.lastRenderTime;
    AVAudioTime *time = render ? [speaker playerTimeForNodeTime:render] : nil;
    int64_t played = time.sampleTime;
    if (queued-played > format.sampleRate/10) return count;
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:(unsigned)count];
    buffer.frameLength = (unsigned)count;
    float *const *channels = buffer.floatChannelData;
    for (size_t i=0;i<count;i++) {
        channels[0][i]=samples[i*2]/32768.f;
        channels[1][i]=samples[i*2+1]/32768.f;
    }
    [speaker scheduleBuffer:buffer completionHandler:nil];
    queued = MAX(played,queued)+(int64_t)count;
    return count;
}
static void sample(int16_t l,int16_t r) { audio((int16_t[]){l,r},1); }
static void poll(void) {}
static int16_t input(unsigned port,unsigned device,unsigned index,unsigned key) {
    return !port && device==RETRO_DEVICE_JOYPAD && key<16 && (buttons & (1u<<key));
}

static void save(void) {
    if (!loaded) return;
    size_t n=retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    void *p=retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    if (p && n) [[NSData dataWithBytes:p length:n] writeToFile:savePath atomically:YES];
}

static BOOL start(NSString *path, BOOL test) {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject
        stringByAppendingPathComponent:NSBundle.mainBundle.bundleIdentifier];
    if (test) dir = NSTemporaryDirectory();
    else [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    systemDir = strdup(dir.fileSystemRepresentation);
    savePath = [dir stringByAppendingPathComponent:@"battery.srm"];
    hdAudio = [[NSBundle.mainBundle objectForInfoDictionaryKey:@"MegaPackHDAudio"] boolValue];
    audioSwitch.state = hdAudio ? NSControlStateValueOn : NSControlStateValueOff;
    retro_set_environment(environment);
    retro_set_video_refresh(video);
    retro_set_audio_sample_batch(audio);
    retro_set_audio_sample(sample);
    retro_set_input_poll(poll);
    retro_set_input_state(input);
    retro_init();
    struct retro_game_info game = {.path=path.fileSystemRepresentation};
    if (!path || !retro_load_game(&game)) return NO;
    loaded=YES;
    retro_set_controller_port_device(0,RETRO_DEVICE_JOYPAD);
    if (test) return YES;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    codes = parseCodes([prefs stringForKey:@"CheatCodes"] ?: @"") ?: @[];
    cheatsEnabled = ![prefs boolForKey:@"CheatsDisabled"];
    applyCodes();
    NSData *ram=[NSData dataWithContentsOfFile:savePath];
    if (ram.length && ram.length==retro_get_memory_size(RETRO_MEMORY_SAVE_RAM))
        memcpy(retro_get_memory_data(RETRO_MEMORY_SAVE_RAM),ram.bytes,ram.length);
    struct retro_system_av_info av;
    retro_get_system_av_info(&av);
    engine=[AVAudioEngine new];
    speaker=[AVAudioPlayerNode new];
    format=[[AVAudioFormat alloc] initStandardFormatWithSampleRate:av.timing.sample_rate channels:2];
    [engine attachNode:speaker];
    [engine connect:speaker to:engine.mainMixerNode format:format];
    if ([engine startAndReturnError:nil]) [speaker play];
    [NSTimer scheduledTimerWithTimeInterval:1/av.timing.fps repeats:YES block:^(NSTimer *t){
        if (NSApp.active) retro_run();
    }];
    [NSTimer scheduledTimerWithTimeInterval:15 repeats:YES block:^(NSTimer *t){ save(); }];
    return YES;
}

@interface Screen : NSView @end
@implementation Screen
- (BOOL)acceptsFirstResponder { return YES; }
// Physical keys in libretro joypad button order.
static unsigned mask(NSEvent *e) {
    const int keys[]={7,6,56,36,126,125,123,124,8,1,0,2};
    for (int i=0;i<12;i++) if (e.keyCode==keys[i]) return 1u<<i;
    return 0;
}
- (void)keyDown:(NSEvent *)e { buttons |= mask(e); }
- (void)keyUp:(NSEvent *)e { buttons &= ~mask(e); }
- (void)flagsChanged:(NSEvent *)e {
    if (e.modifierFlags & NSEventModifierFlagShift) buttons |= 4; else buttons &= ~4u;
}
@end

@interface Player : NSObject <NSApplicationDelegate> @end
@implementation Player
- (void)toggleAudio:(id)sender {
    toggleAudioMode();
}

- (void)toggleCheats:(id)sender {
    cheatsEnabled = !cheatsEnabled;
    [NSUserDefaults.standardUserDefaults setBool:!cheatsEnabled forKey:@"CheatsDisabled"];
    applyCodes();
}

- (void)editCheats:(id)sender {
    buttons=0;
    NSAlert *alert=[NSAlert new];
    alert.messageText=@"Cheat codes";
    alert.informativeText=@"Enter one Game Genie (XXXX-XXXX) or Pro Action Replay (123456:ABCD) code per line. Clear the list to remove all codes. Some changes require restarting the game.";
    [alert addButtonWithTitle:@"Save & Enable"];
    [alert addButtonWithTitle:@"Cancel"].keyEquivalent=@"\033";
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,350,160)];
    scroll.hasVerticalScroller=YES;
    scroll.borderType=NSBezelBorder;
    NSTextView *editor=[[NSTextView alloc] initWithFrame:scroll.contentView.bounds];
    editor.richText=NO;
    editor.automaticDashSubstitutionEnabled=NO;
    editor.automaticSpellingCorrectionEnabled=NO;
    editor.font=[NSFont monospacedSystemFontOfSize:15 weight:NSFontWeightRegular];
    editor.string=[codes componentsJoinedByString:@"\n"];
    scroll.documentView=editor;
    alert.accessoryView=scroll;
    alert.window.initialFirstResponder=editor;
    while ([alert runModal]==NSAlertFirstButtonReturn) {
        NSArray *parsed=parseCodes(editor.string);
        if (!parsed) {
            alert.messageText=@"Check the code format (maximum 100 codes)";
            continue;
        }
        codes=parsed;
        [NSUserDefaults.standardUserDefaults setObject:[codes componentsJoinedByString:@"\n"] forKey:@"CheatCodes"];
        cheatsEnabled=YES;
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"CheatsDisabled"];
        applyCodes();
        break;
    }
    [window makeFirstResponder:window.contentView];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSBundle *bundle=NSBundle.mainBundle;
    NSString *name=[bundle objectForInfoDictionaryKey:@"CFBundleName"];
    NSMenu *bar=[NSMenu new], *menu=[NSMenu new];
    [bar addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu=menu;
    [menu addItemWithTitle:@"Full Screen" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
    [menu addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *edit=[[NSMenu alloc] initWithTitle:@"Edit"];
    [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""].submenu=edit;
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenu *sound=[[NSMenu alloc] initWithTitle:@"Audio"];
    [bar addItemWithTitle:@"Audio" action:nil keyEquivalent:@""].submenu=sound;
    audioSwitch=[sound addItemWithTitle:@"HD Audio" action:@selector(toggleAudio:) keyEquivalent:@""];
    audioSwitch.target=self;
    NSMenu *cheats=[[NSMenu alloc] initWithTitle:@"Cheats"];
    [bar addItemWithTitle:@"Cheats" action:nil keyEquivalent:@""].submenu=cheats;
    [cheats addItemWithTitle:@"Edit Codes..." action:@selector(editCheats:) keyEquivalent:@"e"].target=self;
    cheatSwitch=[cheats addItemWithTitle:@"Enable Cheats" action:@selector(toggleCheats:) keyEquivalent:@""];
    cheatSwitch.target=self;
    NSApp.mainMenu=bar;
    NSRect screen=NSScreen.mainScreen.visibleFrame;
    CGFloat scale=MIN(1, MIN(screen.size.width/HDWidth,(screen.size.height-60)/HDHeight));
    window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,HDWidth*scale,HDHeight*scale)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable|NSWindowStyleMaskMiniaturizable
        backing:NSBackingStoreBuffered defer:NO];
    window.title=name;
    window.subtitle=@"Arrows: Move    Z X C: A B C    A S D: X Y Z    Return: Start    Shift: Mode";
    window.contentAspectRatio=NSMakeSize(16,9);
    window.contentView=[Screen new];
    window.contentView.wantsLayer=YES;
    window.contentView.layer.backgroundColor=NSColor.blackColor.CGColor;
    window.contentView.layer.contentsGravity=kCAGravityResizeAspect;
    window.contentView.layer.magnificationFilter=kCAFilterNearest;
    [window center];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:window.contentView];
    [NSApp activateIgnoringOtherApps:YES];
    if (!start([bundle pathForResource:@"cartridge" ofType:@"md"],NO)) {
        NSAlert *alert=[NSAlert new];
        alert.messageText=@"Genesis Plus GX could not load this cartridge.";
        [alert runModal];
        [NSApp terminate:nil];
    }
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return YES; }
- (void)applicationDidResignActive:(NSNotification *)note { buttons=0; save(); }
- (void)applicationWillTerminate:(NSNotification *)note {
    save();
    if (loaded) retro_unload_game();
    retro_deinit();
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc==2 && !strcmp(argv[1],"--test")) {
            if (!start([NSBundle.mainBundle pathForResource:@"cartridge" ofType:@"md"],YES)) return 1;
            for (int i=0;i<120;i++) retro_run();
            printf("%u frames, %ux%u -> %zux%zu\n",frames,sourceWidth,sourceHeight,outputWidth,outputHeight);
            if (!frames || outputWidth!=1280 || outputHeight!=720) return 2;
            if (!hd[360][640] || hd[360][159] || hd[360][1120]) return 3;
            for (int i=0; i<3; i++) {
                if (!requestedFM || strcmp(requestedFM,hdAudio ? "mame (enhanced ym3438)" : "mame (ym2612)")) return 8;
                printf("Core requested FM: %s\n",requestedFM);
                if (i==2) break;
                requestedFM=NULL;
                toggleAudioMode();
                retro_run();
            }
            if (parseCodes(@"IIII-OOOO") || parseCodes(@"abcd-efgh+FF0100:ABCD").count!=2) return 4;
            uint8_t *ram=retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM);
            if (!ram || retro_get_memory_size(RETRO_MEMORY_SYSTEM_RAM)<0x102) return 5;
            codes=parseCodes(@"ff0100:abcd");
            cheatsEnabled=YES;
            applyCodes();
            retro_run();
            if (!((ram[256]==0xab && ram[257]==0xcd) || (ram[256]==0xcd && ram[257]==0xab))) return 6;
            cheatsEnabled=NO;
            applyCodes();
            ram[256]=ram[257]=0;
            retro_run();
            if (ram[256] || ram[257]) return 7;
            puts("Cheat enabled and disabled successfully");
            return 0;
        }
        __attribute__((objc_precise_lifetime)) Player *delegate=[Player new];
        [NSApplication sharedApplication].delegate=delegate;
        [NSApp run];
    }
}
