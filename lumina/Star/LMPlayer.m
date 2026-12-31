#import "LMPlayer.h"
#import "LMArt.h"
#import "LMPlayback.h"
#import "LMLibrary.h"
#import "LMDraw.h"
#import "LMTogether.h"
#import "LMDeskStyle.h"
#import "LMYUV.h"
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <OpenGL/OpenGL.h>
#import <Carbon/Carbon.h>
#include "LMEngine.h"

#define SEEK_BACK   10.0
#define SEEK_FWD    30.0
#define SEEK_SETTLE 1.2         /* seconds without input before a seek is carried out */
#define STEP_WINDOW 3.0         /* presses this close together make the skips grow */
#define STEP_HOLD 15.0          /* once at 10 min, a press in the same direction this soon stays at 10 min */
#define OVERLAY_IDLE 4.0

/* ---------------- the video ---------------- */

static const char *fp709 =
    "!!ARBfp1.0\n"
    "TEMP yuv, rgb;\n"
    "TEX yuv.x, fragment.texcoord[0], texture[0], RECT;\n"
    "TEX yuv.y, fragment.texcoord[1], texture[1], RECT;\n"
    "TEX yuv.z, fragment.texcoord[1], texture[2], RECT;\n"
    "SUB yuv, yuv, {0.0627451, 0.5019608, 0.5019608, 0};\n"
    "MUL yuv.x, yuv.x, 1.1643836;\n"
    "MAD rgb.x, yuv.z, 1.7927411, yuv.x;\n"
    "MAD rgb.y, yuv.y, -0.2132486, yuv.x;\n"
    "MAD rgb.y, yuv.z, -0.5329093, rgb.y;\n"
    "MAD rgb.z, yuv.y, 2.1124018, yuv.x;\n"
    "MOV rgb.w, 1;\n"
    "MOV result.color, rgb;\n"
    "END\n";
static const char *fp601 =
    "!!ARBfp1.0\n"
    "TEMP yuv, rgb;\n"
    "TEX yuv.x, fragment.texcoord[0], texture[0], RECT;\n"
    "TEX yuv.y, fragment.texcoord[1], texture[1], RECT;\n"
    "TEX yuv.z, fragment.texcoord[1], texture[2], RECT;\n"
    "SUB yuv, yuv, {0.0627451, 0.5019608, 0.5019608, 0};\n"
    "MUL yuv.x, yuv.x, 1.1643836;\n"
    "MAD rgb.x, yuv.z, 1.5960268, yuv.x;\n"
    "MAD rgb.y, yuv.y, -0.3917623, yuv.x;\n"
    "MAD rgb.y, yuv.z, -0.8129676, rgb.y;\n"
    "MAD rgb.z, yuv.y, 2.0172321, yuv.x;\n"
    "MOV rgb.w, 1;\n"
    "MOV result.color, rgb;\n"
    "END\n";

@interface LMVideoView : NSOpenGLView {
    CVDisplayLinkRef link;
    GLuint tex[3], prog;
    int texW, texH, useFP, ready, needsDraw, hd;
    double aspect;
    AVFrame *current;
    uint8_t *packed;                 /* tier B: one band of the picture as ARGB (see -upload:) */
    int selfCheck;                   /* frames still to read back and check (LMGLSelfCheck) */
    int packPitch;                   /* its row length in bytes (a multiple of 16) */
    lm_engine *engine;
    NSLock *engineLock;
    LMPlayer *owner;
    CARenderer *renderer;            /* the overlay, drawn into this context after the picture */
    CALayer *overlay;
    volatile int overlayOn;
@public
    volatile long ticks, draws;
    volatile int drawPending;
}
- (void)setOwner:(LMPlayer *)o;
- (void)setOverlay:(CALayer *)l;
- (void)setOverlayVisible:(BOOL)v;
- (BOOL)overlayVisible;
- (void)overlayChanged;
- (void)drawFromMain;
- (void)drawCurrent;
- (void)drawOverlay;
- (void)setEngine:(lm_engine *)e;
- (void)tick;
- (void)stop;
@end

static CVReturn linkCallback(CVDisplayLinkRef l, const CVTimeStamp *now, const CVTimeStamp *out,
                             CVOptionFlags fi, CVOptionFlags *fo, void *ctx)
{
    NSAutoreleasePool *p = [[NSAutoreleasePool alloc] init];
    [(LMVideoView *)ctx tick];
    [p release];
    return kCVReturnSuccess;
}

#define LM_BAND 16           /* rows per band in the tier-B conversion (even: the chroma rows are half as many) */

@implementation LMVideoView

- (void)setOwner:(LMPlayer *)o { owner = o; }

/* the overlay (bar, Skip, Up Next, menus) is drawn by Core Animation into this OpenGL
   context, in the same pass as the picture: no second window to composite (a transparent
   window over the video halved the display loop on the quad and cost the Cube frames) */
- (void)setOverlay:(CALayer *)l
{
    [overlay autorelease];
    overlay = [l retain];
}
- (void)setOverlayVisible:(BOOL)v
{
    if (overlayOn != v) {
        overlayOn = v;
        needsDraw = 1;
    }
}
- (BOOL)overlayVisible { return overlayOn; }

/* While the overlay shows, frames are drawn on the main thread: Core Animation on 10.5
   only gives a CARenderer the layer changes when it renders on the thread that commits
   them (tested: from the display link thread it drew nothing). The video thread still
   picks and uploads frames on time and asks for a draw; requests don't pile up. */
- (void)drawFromMain
{
    CGLContextObj cgl = [[self openGLContext] CGLContextObj];
    drawPending = 0;
    if (!overlayOn)
        return;
    CGLLockContext(cgl);
    [[self openGLContext] makeCurrentContext];
    [self drawCurrent];
    [owner performSelector:@selector(overlayWillDraw)];
    [self drawOverlay];
    [[self openGLContext] flushBuffer];
    CGLUnlockContext(cgl);
}
- (void)overlayChanged
{
    if (overlayOn)
        needsDraw = 1;
}

/* (main thread, context locked and current) */
- (void)drawOverlay
{
    NSRect b = [self bounds];
    if (!overlay)
        return;
    if (!renderer) {
        renderer = [[CARenderer rendererWithCGLContext:[[self openGLContext] CGLContextObj] options:nil] retain];
        renderer.layer = overlay;
    }
    renderer.bounds = CGRectMake(0, 0, b.size.width, b.size.height);
    [renderer beginFrameAtTime:CACurrentMediaTime() timeStamp:NULL];
    [renderer addUpdateRect:renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glDisable(GL_BLEND);
}
- (BOOL)acceptsFirstResponder { return YES; }
- (void)keyDown:(NSEvent *)e
{
    if (![owner performAction:LMActionForKey(e)])
        [super keyDown:e];
    [self overlayChanged];           /* the bar or a menu moved: show it now, not at the next frame */
}
- (void)mouseMoved:(NSEvent *)e { [owner performSelector:@selector(mouseMovedIn:) withObject:e]; }
- (void)mouseDown:(NSEvent *)e { [owner performSelector:@selector(mouseDownIn:) withObject:e]; }
- (void)mouseDragged:(NSEvent *)e { [owner performSelector:@selector(mouseDraggedIn:) withObject:e]; }
- (void)mouseUp:(NSEvent *)e { [owner performSelector:@selector(mouseUpIn:) withObject:e]; }

- (void)prepareOpenGL
{
    GLint one = 1;
    const char *ext = (const char *)glGetString(GL_EXTENSIONS);
    [[self openGLContext] setValues:&one forParameter:NSOpenGLCPSwapInterval];
    useFP = ext && strstr(ext, "GL_ARB_fragment_program") && ![[NSUserDefaults standardUserDefaults] boolForKey:@"LMForceYCbCr"]
            && ![[[NSUserDefaults standardUserDefaults] stringForKey:@"LMVideoOutput"] isEqual:@"Compatible"];
    [[NSUserDefaults standardUserDefaults] setObject:[NSString stringWithFormat:@"OpenGL, %s", glGetString(GL_RENDERER)] forKey:@"LMRenderer"];
    NSLog(@"Lumina: video on %s (%s), %s", glGetString(GL_RENDERER), glGetString(GL_VERSION),
          useFP ? "fragment program" : "RGB textures, converted by the processor");
    glDisable(GL_DEPTH_TEST);
    glClearColor(0, 0, 0, 1);
    engineLock = [[NSLock alloc] init];
    /* the processor-converted path (tier B) reads its first frame back from the GPU and compares it with the exact C
       conversion, once per video, and says so in the log (LMGLSelfCheck YES: the first three frames) */
    selfCheck = [[NSUserDefaults standardUserDefaults] boolForKey:@"LMGLSelfCheck"] ? 3 : 1;
    needsDraw = 1;
    CVDisplayLinkCreateWithActiveCGDisplays(&link);
    CVDisplayLinkSetOutputCallback(link, linkCallback, self);
    CVDisplayLinkSetCurrentCGDisplay(link, CGMainDisplayID());
    CVDisplayLinkStart(link);
}

- (void)reshape
{
    [super reshape];
    needsDraw = 1;
}

- (void)freeTextures
{
    if (!ready)
        return;
    glDeleteTextures(useFP ? 3 : 1, tex);
    if (prog)
        glDeleteProgramsARB(1, &prog);
    prog = 0;
    free(packed);
    packed = NULL;
    ready = 0;
}

- (void)makeTextures
{
    int i;
    texW = lm_engine_width(engine);
    texH = lm_engine_height(engine);
    hd = lm_engine_is_hd(engine);
    aspect = lm_engine_aspect(engine);
    if (useFP) {
        const char *src = hd ? fp709 : fp601;
        glGenTextures(3, tex);
        for (i = 0; i < 3; i++) {
            int w = i ? (texW + 1) / 2 : texW, h = i ? (texH + 1) / 2 : texH;
            glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[i]);
            glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_LUMINANCE8, w, h, 0, GL_LUMINANCE, GL_UNSIGNED_BYTE, NULL);
        }
        glGenProgramsARB(1, &prog);
        glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, prog);
        glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, strlen(src), src);
        if (glGetError() != GL_NO_ERROR) {
            NSLog(@"Lumina: fragment program refused, using YCbCr textures");
            glDeleteTextures(3, tex);
            useFP = 0;
        }
    }
    if (!useFP) {
        glGenTextures(1, tex);
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[0]);
        glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_RECTANGLE_EXT, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        /* tier B: an ordinary RGBA texture; the processor converts each band (LMYUV, AltiVec) */
        packPitch = (texW * 4 + 15) & ~15;
        glTexImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, GL_RGBA8, texW, texH, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, NULL);
        packed = malloc(packPitch * LM_BAND + 16);
    }
    ready = 1;
}

- (void)setEngine:(lm_engine *)e
{
    CGLContextObj cgl = [[self openGLContext] CGLContextObj];
    [engineLock lock];
    CGLLockContext(cgl);
    [[self openGLContext] makeCurrentContext];
    engine = e;
    if (current)
        av_frame_free(&current);
    if (e && ready && (lm_engine_width(e) != texW || lm_engine_height(e) != texH || lm_engine_is_hd(e) != hd))
        [self freeTextures];
    needsDraw = 1;
    CGLUnlockContext(cgl);
    [engineLock unlock];
}

- (void)upload:(AVFrame *)f
{
    if (useFP) {
        int i;
        for (i = 0; i < 3; i++) {
            int w = i ? (texW + 1) / 2 : texW, h = i ? (texH + 1) / 2 : texH;
            glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[i]);
            glPixelStorei(GL_UNPACK_ROW_LENGTH, f->linesize[i]);
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, 0, w, h, GL_LUMINANCE, GL_UNSIGNED_BYTE, f->data[i]);
        }
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
    } else {
        /* tier B: the processor converts the planar picture to RGB (AltiVec, LMYUV), in bands of LM_BAND rows into one
           small buffer that stays in the CPU's cache, each band uploaded as it's made. (YCbCr textures were tried
           first: drawing a freshly uploaded one makes the 10.5 drivers convert it on the CPU, 17 ms a 540p frame on a
           GeForce 6200 and 60 ms on a Radeon 9000; lumina/gpu/uploadbench.c.) */
        int y0;
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[0]);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, packPitch / 4);
        for (y0 = 0; y0 < texH; y0 += LM_BAND) {
            int n = texH - y0 < LM_BAND ? texH - y0 : LM_BAND;
            lm_yuv420_argb(f->data[0] + y0 * f->linesize[0], f->linesize[0],
                           f->data[1] + (y0 / 2) * f->linesize[1], f->linesize[1],
                           f->data[2] + (y0 / 2) * f->linesize[2], f->linesize[2],
                           packed, packPitch, texW, n, hd);
            glTexSubImage2D(GL_TEXTURE_RECTANGLE_EXT, 0, 0, y0, texW, n, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, packed);
        }
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        if (selfCheck > 0) {            /* defaults write ... LMGLSelfCheck YES: the first frames are read back from the GPU and compared */
            uint8_t *back = malloc(packPitch * texH + 16), *ref = malloc(packPitch * texH + 16);
            int bad = 0, r, c, worst = 0;
            selfCheck--;
            glPixelStorei(GL_PACK_ROW_LENGTH, packPitch / 4);
            glGetTexImage(GL_TEXTURE_RECTANGLE_EXT, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, back);
            glPixelStorei(GL_PACK_ROW_LENGTH, 0);
            lm_yuv420_argb_c(f->data[0], f->linesize[0], f->data[1], f->linesize[1], f->data[2], f->linesize[2], ref, packPitch, texW, texH, hd);
            for (r = 0; r < texH; r++)
                for (c = 0; c < texW * 4; c++) {
                    int d = abs(back[r * packPitch + c] - ref[r * packPitch + c]);
                    if (d > worst) worst = d;
                    if (d > 2) { bad++; break; }
                }
            NSLog(@"Lumina: tier B self-check: %dx%d, %d of %d rows differ from the CPU reference (worst %d) (%s)", texW, texH, bad, texH, worst, bad ? "MISMATCH" : "OK");
            free(back);
            free(ref);
        }
    }
}

- (void)drawCurrent
{
    NSRect b = [self bounds];
    double va = b.size.width / b.size.height, qw = b.size.width, qh = b.size.height, x0, y0;
    glViewport(0, 0, b.size.width, b.size.height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, b.size.width, 0, b.size.height, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClear(GL_COLOR_BUFFER_BIT);
    glColor4f(1, 1, 1, 1);
    if (!current || !ready)
        return;
    if (aspect > va)
        qh = qw / aspect;          /* bars above and below */
    else
        qw = qh * aspect;          /* bars at the sides */
    x0 = (b.size.width - qw) / 2;
    y0 = (b.size.height - qh) / 2;
    if (useFP) {
        double cw = texW / 2.0, ch = texH / 2.0;
        glActiveTexture(GL_TEXTURE0); glEnable(GL_TEXTURE_RECTANGLE_EXT); glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[0]);
        glActiveTexture(GL_TEXTURE1); glEnable(GL_TEXTURE_RECTANGLE_EXT); glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[1]);
        glActiveTexture(GL_TEXTURE2); glEnable(GL_TEXTURE_RECTANGLE_EXT); glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[2]);
        glEnable(GL_FRAGMENT_PROGRAM_ARB);
        glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, prog);
        glBegin(GL_QUADS);
        glMultiTexCoord2f(GL_TEXTURE0, 0, texH);    glMultiTexCoord2f(GL_TEXTURE1, 0, ch);  glVertex2f(x0, y0);
        glMultiTexCoord2f(GL_TEXTURE0, texW, texH); glMultiTexCoord2f(GL_TEXTURE1, cw, ch); glVertex2f(x0 + qw, y0);
        glMultiTexCoord2f(GL_TEXTURE0, texW, 0);    glMultiTexCoord2f(GL_TEXTURE1, cw, 0);  glVertex2f(x0 + qw, y0 + qh);
        glMultiTexCoord2f(GL_TEXTURE0, 0, 0);       glMultiTexCoord2f(GL_TEXTURE1, 0, 0);   glVertex2f(x0, y0 + qh);
        glEnd();
        glDisable(GL_FRAGMENT_PROGRAM_ARB);
        glActiveTexture(GL_TEXTURE2); glDisable(GL_TEXTURE_RECTANGLE_EXT);
        glActiveTexture(GL_TEXTURE1); glDisable(GL_TEXTURE_RECTANGLE_EXT);
        glActiveTexture(GL_TEXTURE0); glDisable(GL_TEXTURE_RECTANGLE_EXT);
    } else {
        glEnable(GL_TEXTURE_RECTANGLE_EXT);
        glBindTexture(GL_TEXTURE_RECTANGLE_EXT, tex[0]);
        glBegin(GL_QUADS);
        glTexCoord2f(0, texH);    glVertex2f(x0, y0);
        glTexCoord2f(texW, texH); glVertex2f(x0 + qw, y0);
        glTexCoord2f(texW, 0);    glVertex2f(x0 + qw, y0 + qh);
        glTexCoord2f(0, 0);       glVertex2f(x0, y0 + qh);
        glEnd();
        glDisable(GL_TEXTURE_RECTANGLE_EXT);
    }
}

/* every refresh (display link thread): a new frame if one is due; redraw only then */
- (void)tick
{
    CGLContextObj cgl = [[self openGLContext] CGLContextObj];
    AVFrame *pick = NULL;
    ticks++;
    if (![engineLock tryLock])
        return;
    if (engine)
        pick = lm_engine_take_frame(engine, NULL);
    if (pick || needsDraw) {
        CGLLockContext(cgl);
        [[self openGLContext] makeCurrentContext];
        if (pick) {
            if (!ready)
                [self makeTextures];
            [self upload:pick];
            if (current)
                av_frame_free(&current);
            current = pick;
        }
        if (!overlayOn) {
            [self drawCurrent];
            [[self openGLContext] flushBuffer];
        } else if (!drawPending) {
            drawPending = 1;
            [self performSelectorOnMainThread:@selector(drawFromMain) withObject:nil waitUntilDone:NO];
        }
        draws++;
        needsDraw = 0;
        CGLUnlockContext(cgl);
    }
    [engineLock unlock];
}

- (void)stop
{
    if (link) {
        CVDisplayLinkStop(link);
        CVDisplayLinkRelease(link);
        link = NULL;
    }
    [engineLock lock];
    engine = NULL;
    if (current)
        av_frame_free(&current);
    [engineLock unlock];
}

- (void)dealloc
{
    [self stop];
    free(packed);
    [engineLock release];
    [renderer release];
    [overlay release];
    [super dealloc];
}
@end

/* borderless windows that still take the keyboard */
@interface LMPlayerWindow : NSWindow
@end
@implementation LMPlayerWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return YES; }
@end

/* ---------------- the player ---------------- */

@interface LMPlayer (Overlay)
- (void)overlayOn;
- (void)overlayOff;
- (BOOL)overlayIsOn;
@end

static int readStream(void *opaque, uint8_t *buf, int size)
{
    return [(LMStream *)opaque read:buf size:size];
}

/* ---- refresh-rate matching (Settings > Match Display Refresh Rate) ----
   The source's rate from Plex's Media videoFrameRate ("24p", "PAL", "NTSC", "60p"...);
   a display mode of the same size whose refresh is a whole multiple of it (24p on 48 or
   72 Hz, PAL on 50 Hz). Most Mac LCDs offer only 60 Hz: then nothing changes. */
static double sourceRate(LMEntry *e)
{
    NSArray *media = [[[e item] dictionary] objectForKey:@"Media"];
    NSString *r = [media isKindOfClass:[NSArray class]] && [media count] ? [[media objectAtIndex:0] objectForKey:@"videoFrameRate"] : nil;
    if (![r isKindOfClass:[NSString class]]) return 0;
    if ([r isEqual:@"24p"]) return 23.976;
    if ([r isEqual:@"PAL"]) return 25;
    if ([r isEqual:@"NTSC"]) return 29.97;
    if ([r isEqual:@"50p"]) return 50;
    if ([r isEqual:@"60p"]) return 59.94;
    return 0;
}

static CFDictionaryRef matchRefresh(double fps)
{
    CGDirectDisplayID d = CGMainDisplayID();
    CFDictionaryRef cur = CGDisplayCurrentMode(d), best = NULL;
    CFArrayRef modes = CGDisplayAvailableModes(d);
    long w = 0, h = 0, bpp = 0;
    double curHz = 0;
    CFIndex i;
    if (fps <= 0 || !cur || !modes)
        return NULL;
    CFNumberGetValue(CFDictionaryGetValue(cur, kCGDisplayWidth), kCFNumberLongType, &w);
    CFNumberGetValue(CFDictionaryGetValue(cur, kCGDisplayHeight), kCFNumberLongType, &h);
    CFNumberGetValue(CFDictionaryGetValue(cur, kCGDisplayBitsPerPixel), kCFNumberLongType, &bpp);
    CFNumberGetValue(CFDictionaryGetValue(cur, kCGDisplayRefreshRate), kCFNumberDoubleType, &curHz);
    for (i = 0; i < CFArrayGetCount(modes); i++) {
        CFDictionaryRef m = CFArrayGetValueAtIndex(modes, i);
        long mw = 0, mh = 0, mb = 0;
        double hz = 0, mult;
        CFNumberGetValue(CFDictionaryGetValue(m, kCGDisplayWidth), kCFNumberLongType, &mw);
        CFNumberGetValue(CFDictionaryGetValue(m, kCGDisplayHeight), kCFNumberLongType, &mh);
        CFNumberGetValue(CFDictionaryGetValue(m, kCGDisplayBitsPerPixel), kCFNumberLongType, &mb);
        CFNumberGetValue(CFDictionaryGetValue(m, kCGDisplayRefreshRate), kCFNumberDoubleType, &hz);
        if (mw != w || mh != h || mb != bpp || hz < 1)
            continue;
        mult = hz / fps;
        if (fabs(mult - floor(mult + 0.5)) < 0.02 && mult >= 0.98) {
            best = m;                     /* the lowest matching multiple wins: fewest repeats */
            break;
        }
    }
    if (!best || fabs(curHz) < 1)
        return NULL;
    {
        double bhz = 0;
        CFNumberGetValue(CFDictionaryGetValue(best, kCGDisplayRefreshRate), kCFNumberDoubleType, &bhz);
        if (fabs(bhz - curHz) < 0.5)
            return NULL;                  /* already right */
        NSLog(@"Lumina: refresh %.2f Hz -> %.2f Hz for %.3f fps", curHz, bhz, fps);
    }
    CFRetain(cur);
    if (CGDisplaySwitchToMode(d, best) != kCGErrorSuccess) {
        CFRelease(cur);
        return NULL;
    }
    return cur;                           /* to switch back to */
}

NSString *LMPref(NSString *key, NSString *fallback)
{
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : fallback);
}

static BOOL autoplayOn(void)
{
    return ![[NSUserDefaults standardUserDefaults] objectForKey:@"LMAutoplay"] ||
           [[NSUserDefaults standardUserDefaults] boolForKey:@"LMAutoplay"];
}

static NSString *timeString(double s)
{
    int t = (int)(s < 0 ? 0 : s + 0.5);
    return t >= 3600 ? [NSString stringWithFormat:@"%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60]
                     : [NSString stringWithFormat:@"%d:%02d", t / 60, t % 60];
}

@interface LMPlayer (Private)
- (void)open:(double)at;
- (void)showOverlay;
- (void)layoutMenu;
- (double)position;
- (void)layoutButtons;
- (void)gotUpThumb:(NSImage *)img;
- (void)updateScrubber;
- (void)tickClock;
- (void)setTitles;
- (void)layoutDeskBar;
- (void)layoutDeskPage;
- (void)testShot:(NSString *)path;
- (void)refreshSettingsRight;
- (void)closePage;
- (void)pageChoose;
- (void)mouseUpIn:(NSEvent *)ev;
- (void)showTogetherNote:(NSString *)n;
- (void)testMouse:(NSString *)kind x:(double)x y:(double)yTop;
- (int)deskButtonAt:(CGPoint)p;
- (void)clickButton:(int)b;
- (void)pageClickAt:(CGPoint)p;
- (void)pageHoverAt:(CGPoint)p;
- (void)openSettings;
- (void)layoutPage;
- (BOOL)isTrailer;
@end

@implementation LMPlayer

- (CATextLayer *)text:(double)size bold:(BOOL)bold white:(double)w
{
    CATextLayer *t = [CATextLayer layer];
    t.font = (CFTypeRef)(bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size]);
    t.fontSize = size;
    t.foregroundColor = LMGrey(w, 1);
    t.anchorPoint = CGPointMake(0, 0);
    t.truncationMode = kCATruncationEnd;
    return t;
}

- (void)makeOverlay:(NSRect)f
{
    NSView *v = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, f.size.width, f.size.height)] autorelease];
    double W = f.size.width, H = f.size.height;
    int i;
    root = [[CALayer layer] retain];
    root.frame = CGRectMake(0, 0, W, H);
    {   /* a soft gradient behind the bar, dark at the bottom (Plex HTPC's) */
        NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(8, 256)] autorelease];
        NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0 alpha:0.88]
                                                       endingColor:[NSColor colorWithCalibratedWhite:0 alpha:0]] autorelease];
        CGImageRef gi;
        [g lockFocus];
        [gr drawInRect:NSMakeRect(0, 0, 8, 256) angle:90];
        [g unlockFocus];
        gi = LMCardImage(g, 8, 256, 0);
        shade = [CALayer layer];
        shade.anchorPoint = CGPointMake(0, 0);
        shade.frame = CGRectMake(0, 0, W, 430 * k);
        shade.contents = (id)gi;
        CGImageRelease(gi);
        [root addSublayer:shade];
    }
    /* the scrubber: a thin track, the played part, an amber dot; a white ghost where a
       skip will land, with the step above it */
    track = [CALayer layer];
    track.anchorPoint = CGPointMake(0, 0);
    track.frame = CGRectMake(60 * k, 160 * k, W - 120 * k, 4 * k);
    track.backgroundColor = LMGrey(1, 0.28);
    bar = [CALayer layer];
    bar.anchorPoint = CGPointMake(0, 0);
    bar.frame = CGRectMake(60 * k, 160 * k, 0, 4 * k);
    bar.backgroundColor = LMGrey(1, 0.8);
    knob = [CALayer layer];
    knob.bounds = CGRectMake(0, 0, 16 * k, 16 * k);
    knob.cornerRadius = 8 * k;                       /* a round colour: allowed */
    knob.backgroundColor = LMAccent();
    ghost = [CALayer layer];
    ghost.bounds = CGRectMake(0, 0, 16 * k, 16 * k);
    ghost.cornerRadius = 8 * k;
    ghost.backgroundColor = LMGrey(1, 1);
    ghost.hidden = YES;
    mark = ghost;
    stepL = LMPillText(26 * k, YES, 1);
    stepL.bounds = CGRectMake(0, 0, 260 * k, 40 * k);
    stepL.anchorPoint = CGPointMake(0.5, 0);
    stepL.hidden = YES;
    /* title, the episode line, times */
    titleL = [self text:44 * k bold:NO white:1];
    titleL.frame = CGRectMake(60 * k, 232 * k, W - 120 * k, 58 * k);
    subL = [self text:26 * k bold:NO white:0.72];
    subL.frame = CGRectMake(60 * k, 188 * k, W - 120 * k, 36 * k);
    timeL = [self text:23 * k bold:NO white:0.9];
    timeL.frame = CGRectMake(60 * k, 112 * k, 300 * k, 32 * k);
    durL = [self text:23 * k bold:NO white:0.9];
    durL.alignmentMode = kCAAlignmentRight;
    durL.frame = CGRectMake(W - 660 * k, 112 * k, 600 * k, 32 * k);
    endL = durL;
    clockL = [self text:28 * k bold:NO white:0.9];
    clockL.alignmentMode = kCAAlignmentRight;
    clockL.frame = CGRectMake(W - 360 * k, H - 90 * k, 300 * k, 40 * k);
    stateL = [self text:34 * k bold:YES white:1];
    stateL.alignmentMode = kCAAlignmentCenter;
    stateL.frame = CGRectMake(0, H / 2 - 24 * k, W, 50 * k);
    {
        NSArray *ls = [NSArray arrayWithObjects:track, bar, ghost, knob, stepL, titleL, subL, timeL, durL, clockL, stateL, nil];
        for (i = 0; i < (int)[ls count]; i++)
            [root addSublayer:[ls objectAtIndex:i]];
    }
    /* the buttons, Plex HTPC's row: subtitles and quality at the left; previous, rewind,
       play, fast forward, next in the middle; the queue and settings at the right */
    {
        NSArray *what = [NSArray arrayWithObjects:@"cc", @"quality", @"prev", @"rew", @"play", @"ff", @"next", @"stop", @"queue", @"vdots", nil];
        double sz = 64 * k, gap = 18 * k, y = 78 * k;
        double xs[10];
        xs[0] = 60 * k; xs[1] = xs[0] + sz + gap;
        for (i = 2; i <= 6; i++)                  /* play in the middle of the screen */
            xs[i] = W / 2 - 2.5 * sz - 2 * gap + (i - 2) * (sz + gap);
        xs[7] = xs[6] + sz + gap;                 /* stop beside next (user, 2026-12-15) */
        xs[9] = W - 60 * k - sz; xs[8] = xs[9] - sz - gap;
        buttons = [[NSMutableArray alloc] init];
        for (i = 0; i < 10; i++) {
            CALayer *bg = [CALayer layer], *ic = [CALayer layer];
            bg.anchorPoint = CGPointMake(0, 0);
            bg.frame = CGRectMake(xs[i], y - sz / 2, sz, sz);
            bg.cornerRadius = sz / 2;               /* a round colour: allowed */
            bg.backgroundColor = LMGrey(1, 0);
            ic.bounds = CGRectMake(0, 0, 34 * k, 34 * k);
            ic.position = CGPointMake(xs[i] + sz / 2, y);
            [root addSublayer:bg];
            [root addSublayer:ic];
            [buttons addObject:[NSMutableArray arrayWithObjects:bg, ic, [what objectAtIndex:i], nil]];
        }
        osdFocus = 4;
    }
    barLayers = [[NSArray alloc] initWithObjects:shade, track, bar, knob, titleL, subL, timeL, durL, clockL, nil];
    /* Skip Intro / Skip Credits: a white pill above the bar, at the right */
    skipBg = [CALayer layer];
    skipBg.anchorPoint = CGPointMake(0, 0);
    skipBg.frame = CGRectMake(W - 40 * k - 250 * k, 230 * k, 250 * k, 60 * k);
    skipBg.backgroundColor = LMGrey(1, 1);
    skipBg.cornerRadius = 6 * k;
    skipBg.hidden = YES;
    skipL = LMPillText(26 * k, YES, 0.08);
    skipL.frame = skipBg.frame;
    skipL.hidden = YES;
    [root addSublayer:skipBg];
    [root addSublayer:skipL];
    /* Up Next: the next episode, a still, a countdown */
    upPanel = [CALayer layer];
    upPanel.anchorPoint = CGPointMake(0, 0);
    upPanel.frame = CGRectMake(W - 40 * k - 640 * k, 230 * k, 640 * k, 200 * k);
    upPanel.backgroundColor = LMGrey(0.08, 0.92);
    upPanel.cornerRadius = 8 * k;
    upPanel.hidden = YES;
    upThumb = [CALayer layer];
    upThumb.anchorPoint = CGPointMake(0, 0);
    upThumb.frame = CGRectMake(16 * k, 16 * k, 297 * k, 167 * k);
    upThumb.backgroundColor = LMGrey(0.2, 1);
    [upPanel addSublayer:upThumb];
    upHead = [self text:20 * k bold:NO white:0.7];
    upHead.frame = CGRectMake(330 * k, 148 * k, 296 * k, 30 * k);
    upHead.string = @"UP NEXT";
    upTitle = [self text:24 * k bold:YES white:1];
    upTitle.wrapped = YES;
    upTitle.frame = CGRectMake(330 * k, 62 * k, 296 * k, 86 * k);
    upCount = [self text:21 * k bold:NO white:0.85];
    upCount.frame = CGRectMake(330 * k, 18 * k, 296 * k, 32 * k);
    [upPanel addSublayer:upHead];
    [upPanel addSublayer:upTitle];
    [upPanel addSublayer:upCount];
    [root addSublayer:upPanel];
    {   /* full-screen pages (Plex HTPC's): slate to brown, a title, rows */
        NSImage *g = [[[NSImage alloc] initWithSize:NSMakeSize(64, 36)] autorelease];
        NSGradient *gr = [[[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.28 green:0.30 blue:0.30 alpha:1]
                                                       endingColor:[NSColor colorWithCalibratedRed:0.24 green:0.15 blue:0.12 alpha:1]] autorelease];
        CGImageRef gi;
        [g lockFocus];
        [gr drawInRect:NSMakeRect(0, 0, 64, 36) angle:-20];
        [g unlockFocus];
        gi = LMCardImage(g, 64, 36, 0);
        pageL = [CALayer layer];
        pageL.anchorPoint = CGPointMake(0, 0);
        pageL.frame = CGRectMake(0, 0, W, H);
        pageL.contents = (id)gi;
        pageL.hidden = YES;
        CGImageRelease(gi);
        pageTitle = LMPillText(56 * k, NO, 0.92);
        pageTitle.frame = CGRectMake(0, H - 230 * k, W, 80 * k);
        [pageL addSublayer:pageTitle];
        pagePane = [CALayer layer];
        pagePane.anchorPoint = CGPointMake(0, 0);
        pagePane.backgroundColor = LMGrey(0, 0.22);
        [pageL addSublayer:pagePane];
        pageRowsL = [[NSMutableArray alloc] init];
        pageRowsR = [[NSMutableArray alloc] init];
        for (i = 0; i < 20; i++) {
            CALayer *bg = [CALayer layer], *ic = [CALayer layer];
            CATextLayer *t = LMPillText(27 * k, NO, 0.92), *v = LMPillText(27 * k, NO, 0.92);
            bg.anchorPoint = CGPointMake(0, 0);
            bg.cornerRadius = 4 * k;
            t.alignmentMode = kCAAlignmentLeft;
            v.alignmentMode = kCAAlignmentRight;
            ic.bounds = CGRectMake(0, 0, 26 * k, 26 * k);
            [pageL addSublayer:bg];
            [pageL addSublayer:t];
            [pageL addSublayer:v];
            [pageL addSublayer:ic];
            [i < 10 ? pageRowsL : pageRowsR addObject:[NSArray arrayWithObjects:bg, t, v, ic, nil]];
        }
        [root addSublayer:pageL];
    }
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"LMOverlayWindow"]) {
        [video setOverlay:root];             /* drawn in the video's own OpenGL pass */
        return;
    }
    [v setLayer:root];                       /* the old way, kept for a card CARenderer fails on */
    [v setWantsLayer:YES];
    overlayWin = [[NSWindow alloc] initWithContentRect:f styleMask:NSBorderlessWindowMask backing:NSBackingStoreBuffered defer:NO];
    [overlayWin setOpaque:NO];
    [overlayWin setBackgroundColor:[NSColor clearColor]];
    [overlayWin setIgnoresMouseEvents:YES];
    [overlayWin setContentView:v];
    [overlayWin setLevel:[videoWin level]];
    [videoWin addChildWindow:overlayWin ordered:NSWindowAbove];
}

- (id)initWithEntry:(LMEntry *)e fromStart:(BOOL)fromStart delegate:(id)d
{
    return [self initWithEntry:e fromStart:fromStart queue:nil delegate:d];
}

- (id)initWithEntry:(LMEntry *)e fromStart:(BOOL)fromStart queue:(NSArray *)q delegate:(id)d
{
    if ((self = [super init])) {
        queue = q ? [[NSMutableArray alloc] initWithArray:q] : nil;
        live = [[[e item] dictionary] objectForKey:@"luminaLiveURL"] != nil;
        autoSkipped = [[NSMutableSet alloc] init];
        NSRect f = [d respondsToSelector:@selector(playerFrame)] ? [d playerFrame] : [[NSScreen mainScreen] frame];
        NSOpenGLPixelFormatAttribute attrs[] = { NSOpenGLPFADoubleBuffer, NSOpenGLPFAAccelerated, 0 };
        NSOpenGLPixelFormat *pf = [[[NSOpenGLPixelFormat alloc] initWithAttributes:attrs] autorelease];
        double resume = fromStart ? 0 : [[e item] number:@"viewOffset"] / 1000.0;
        double back = [LMPref(@"LMRewindResume", @"0") doubleValue];
        id startAt = [[[e item] dictionary] objectForKey:@"luminaStartAt"];
        if (resume > back && back > 0)
            resume -= back;                    /* Settings > Rewind on Resume */
        if ([startAt isKindOfClass:[NSNumber class]])
            resume = MAX(0, [startAt doubleValue]);   /* joining a Watch Together room: where it is */
        if ([LMPref(@"LMRefreshMatch", @"Off") isEqual:@"On"])
            savedMode = matchRefresh(sourceRate(e));
        k = f.size.height / 1080.0;
        delegate = d;
        entry = [e retain];
        videoWin = [[LMPlayerWindow alloc] initWithContentRect:f styleMask:NSBorderlessWindowMask
                                                       backing:NSBackingStoreBuffered defer:NO];
        [videoWin setBackgroundColor:[NSColor blackColor]];
        [videoWin setLevel:NSNormalWindowLevel + 1];
        [videoWin setAcceptsMouseMovedEvents:YES];
        video = [[LMVideoView alloc] initWithFrame:NSMakeRect(0, 0, f.size.width, f.size.height) pixelFormat:pf];
        [video setOwner:self];
        [videoWin setContentView:video];
        desk = [[[NSUserDefaults standardUserDefaults] stringForKey:@"LMSkin"] isEqual:@"Desktop"];
        deskHover = pageHover = -1;
        deskHoverX = -1;
        [self makeOverlay:f];
        if (desk)
            [self layoutDeskBar];
        [videoWin makeKeyAndOrderFront:nil];
        [videoWin makeFirstResponder:video];
        [self setTitles];
        playback = [[LMPlayback alloc] initWithEntry:e quality:LMQualityFrom(LMChosenQuality())];
        uiTimer = [[NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(uiTick:) userInfo:nil repeats:YES] retain];
        UpdateSystemActivity(UsrActivity);
        [self showOverlay];
        [self open:resume];
        [NSThread detachNewThreadSelector:@selector(tvThread:) toTarget:self withObject:e];
    }
    return self;
}

/* ---- the TV flow: markers, the next episode, Skip, Up Next ---- */

- (void)tvThread:(LMEntry *)e
{
    NSAutoreleasePool *pool;
    if (live)
        return;                     /* no markers, no next episode on a channel */
    pool = [[NSAutoreleasePool alloc] init];
    NSArray *m = [LMPlayback markersOf:e];
    LMEntry *n = nil;
    if (!queue && [[[e item] typeName] isEqual:@"episode"])
        n = [LMPlayback episodeAfter:e];
    [self performSelectorOnMainThread:@selector(gotTV:) withObject:
     [NSDictionary dictionaryWithObjectsAndKeys:m, @"markers", n, @"next", nil] waitUntilDone:NO];
    [pool release];
}

- (void)gotTV:(NSDictionary *)d
{
    NSImage *img;
    [markers release];
    markers = [[d objectForKey:@"markers"] retain];
    [nextEntry release];
    nextEntry = [queue count] ? [[queue objectAtIndex:0] retain] : [[d objectForKey:@"next"] retain];
    tvLooked = YES;
    {
        NSMutableString *ms = [NSMutableString string];
        NSEnumerator *me = [markers objectEnumerator];
        NSDictionary *m;
        while ((m = [me nextObject]))
            [ms appendFormat:@" %@ %@-%@", [m objectForKey:@"type"], timeString([[m objectForKey:@"start"] doubleValue]),
                             timeString([[m objectForKey:@"end"] doubleValue])];
        NSLog(@"Lumina: markers:%@; next: %@", [ms length] ? ms : @" none", nextEntry ? [nextEntry subtitle] : @"none");
    }
    if (!nextEntry)
        return;
    if ([[[nextEntry item] typeName] isEqual:@"episode"]) {
        upHead.string = [NSString stringWithFormat:@"UP NEXT  \u00b7  S%d E%d", [[nextEntry item] parentIndex], [[nextEntry item] index]];
        upTitle.string = [[nextEntry item] title];
    } else {
        upHead.string = @"UP NEXT";
        upTitle.string = [nextEntry title];
    }
    img = [[LMArt shared] image:[nextEntry widePath] client:[[nextEntry server] client] width:(int)(297 * k) height:(int)(167 * k)
                            for:self selector:@selector(gotUpThumb:)];
    if (img)
        [self gotUpThumb:img];
}

- (void)gotUpThumb:(NSImage *)img
{
    CGImageRef c = LMCardImage(img, (int)(297 * k), (int)(167 * k), 4 * k);
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    upThumb.contents = (id)c;
    [CATransaction commit];
    CGImageRelease(c);
}

/* the overlay window, with or without the bar (the Skip button and Up Next can show alone) */
- (void)orderOverlayIn
{
    [self overlayOn];
}

- (void)overlayOn
{
    if (overlayWin) {
        if (![overlayWin isVisible])
            [videoWin addChildWindow:overlayWin ordered:NSWindowAbove];
        [overlayWin setAlphaValue:1.0];
    } else
        [video setOverlayVisible:YES];
}

- (void)overlayOff
{
    if (overlayWin) {
        [overlayWin setAlphaValue:0.0];
        [videoWin removeChildWindow:overlayWin];
        [overlayWin orderOut:nil];
    } else
        [video setOverlayVisible:NO];
}

- (BOOL)overlayIsOn
{
    return overlayWin ? [overlayWin isVisible] : [video overlayVisible];
}

- (void)setBarHidden:(BOOL)h
{
    int i;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    for (i = 0; i < (int)[barLayers count]; i++)
        ((CALayer *)[barLayers objectAtIndex:i]).hidden = h;
    for (i = 0; i < (int)[buttons count]; i++) {
        ((CALayer *)[[buttons objectAtIndex:i] objectAtIndex:0]).hidden = h;
        ((CALayer *)[[buttons objectAtIndex:i] objectAtIndex:1]).hidden = h;
    }
    if (h)
        mark.hidden = YES;
    [CATransaction commit];
}

- (BOOL)extrasShown
{
    return !skipBg.hidden || upShown;
}

- (void)showSkip:(NSDictionary *)m
{
    BOOL intro = [[m objectForKey:@"type"] isEqual:@"intro"];
    if (m == skipMarker && !skipBg.hidden)
        return;
    [skipMarker autorelease];
    skipMarker = [m retain];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    skipL.string = intro ? @"Skip Intro" : @"Skip Credits";
    skipBg.hidden = NO;
    skipL.hidden = NO;
    [CATransaction commit];
    [self orderOverlayIn];
    if (!overlayShown)
        [self setBarHidden:YES];
}

- (void)hideSkip
{
    if (skipBg.hidden)
        return;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    skipBg.hidden = YES;
    skipL.hidden = YES;
    [CATransaction commit];
    [skipMarker release];
    skipMarker = nil;
}

- (void)showUpNext:(double)seconds
{
    if (!nextEntry || upShown)
        return;            /* the countdown is set once, when the panel appears: it was reset on
                              every tick (to the time left, which stuck at 4 s when the stream
                              ended before the listed length; to 10 s all through the credits) */
    upDeadline = [NSDate timeIntervalSinceReferenceDate] + seconds;
    upShown = YES;
    [self hideSkip];
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    upPanel.hidden = NO;
    [CATransaction commit];
    [self orderOverlayIn];
    if (!overlayShown)
        [self setBarHidden:YES];
}

- (void)hideUpNext
{
    upShown = NO;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    upPanel.hidden = YES;
    [CATransaction commit];
}

- (void)skipNow
{
    NSDictionary *m = skipMarker;
    double dur = [playback duration], end = [[m objectForKey:@"end"] doubleValue];
    if (!m)
        return;
    if ([[m objectForKey:@"type"] isEqual:@"credits"] && (nextEntry || end >= dur - 2)) {
        [self hideSkip];
        if (nextEntry)                         /* the credits run to the end: next, or done */
            wantNext = YES;
        else
            [self performSelector:@selector(stop) withObject:nil afterDelay:0];
        return;
    }
    [autoSkipped addObject:m];
    seekTarget = MIN(end, dur > 0 ? dur - 5 : end);
    seeking = YES;
    lastInput = [NSDate timeIntervalSinceReferenceDate] - SEEK_SETTLE;
    [self hideSkip];
}

/* a cinema trailer (a clip, ahead of a movie): Next skips it, its end starts the next */
- (BOOL)isTrailer
{
    return [[[entry item] typeName] isEqual:@"clip"] && nextEntry != nil;
}

/* every tick: which marker we're in, the Skip button, Up Next's countdown */
- (void)tvTick:(double)pos now:(double)now
{
    NSDictionary *in = nil, *m;
    NSEnumerator *e;
    double dur = [playback duration];
    if (!tvLooked || seeking || opening || closed)
        return;
    e = [markers objectEnumerator];
    while ((m = [e nextObject]))
        if (pos >= [[m objectForKey:@"start"] doubleValue] && pos < [[m objectForKey:@"end"] doubleValue] - 1)
            in = m;
    if (in && [[in objectForKey:@"type"] isEqual:@"intro"]) {
        NSString *mode = LMPref(@"LMSkipIntro", @"Manual");
        if ([mode isEqual:@"Automatic"] && ![autoSkipped containsObject:in]) {
            [self showSkip:in];
            skipL.string = @"Skipping Intro";
            NSLog(@"Lumina: skipping the intro (%.0f-%.0f s)", [[in objectForKey:@"start"] doubleValue], [[in objectForKey:@"end"] doubleValue]);
            [self skipNow];
        } else if (![mode isEqual:@"Off"] && ![autoSkipped containsObject:in])
            [self showSkip:in];
        else
            [self hideSkip];
    } else if (in) {                               /* credits */
        NSString *mode = LMPref(@"LMSkipCredits", @"Manual");
        if (nextEntry && autoplayOn() && [mode isEqual:@"Automatic"]) {
            NSLog(@"Lumina: skipping the credits to the next episode");
            wantNext = YES;
        }
        else if (nextEntry && autoplayOn() && !upDismissed)
            [self showUpNext:[LMPref(@"LMAutoplaySeconds", @"10") doubleValue]];
        else if (![mode isEqual:@"Off"] && !upShown)
            [self showSkip:in];
    } else {
        [self hideSkip];
        /* no credits marker: Up Next for the last 20 seconds of an episode */
        if (nextEntry && autoplayOn() && !upDismissed && dur > 120 && pos > dur - 20 && ![markers count] &&
            [[[entry item] typeName] isEqual:@"episode"])
            [self showUpNext:MAX(3, dur - pos)];
    }
    if (upShown) {
        int left = (int)ceil(upDeadline - now);
        upCount.string = [NSString stringWithFormat:@"Playing in %d", MAX(0, left)];
        {
            double hours = [LMPref(@"LMPassout", @"Off") doubleValue];
            if (hours > 0 && now - lastInput > hours * 3600) {      /* asleep? don't go on */
                upCount.string = @"Still watching? Return plays it";
            } else if (now >= upDeadline)
                wantNext = YES;
        }
    }
}

- (void)playNext
{
    if (!nextEntry || closed)
        return;
    playNextEntry = [nextEntry retain];
    if ([queue count])
        [queue removeObjectAtIndex:0];
    NSLog(@"Lumina: up next: %@ %@", [nextEntry title], [nextEntry subtitle]);
    [self stop];
}

- (void)dealloc
{
    [entry release]; [videoWin release]; [overlayWin release]; [video release]; [root release];
    [menuItems release]; [menuChoices release]; [buttons release]; [playback release]; [stream release]; [uiTimer release];
    [markers release]; [queue release]; [nextEntry release]; [playNextEntry release]; [skipMarker release];
    [autoSkipped release]; [barLayers release];
    [pageRowsL release]; [pageRowsR release]; [pageKind release]; [pageLeft release]; [pageRight release];
    [super dealloc];
}

/* ---- opening (a worker thread: the server and the stream header take a while) ---- */

- (void)openThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    double at = [[a objectAtIndex:0] doubleValue];
    int gen = [[a objectAtIndex:1] intValue];
    NSString *why = nil;
    LMStream *s;
    lm_engine *e = NULL;
    if (live) {                     /* a Live TV channel: its own HLS, read live */
        NSDictionary *d = [[entry item] dictionary];
        LMQuality q = [playback quality];
        s = [[[LMLiveStream alloc] initWithURL:[d objectForKey:@"luminaLiveURL"] plexHeaders:[d objectForKey:@"luminaLiveHeaders"]
                                       maxKbps:q.kbps maxHeight:q.height] autorelease];
        [s start];
        NSLog(@"Lumina: live: %@", [d objectForKey:@"title"]);
    } else
        s = [playback openAt:at why:&why];
    if (s) {
        lm_engine_options opt;
        memset(&opt, 0, sizeof opt);
        opt.skipLoopFilter = [playback quality].skipLoopFilter;
        opt.startAt = at;
        opt.passthrough = LMPassthroughOn();
        opt.boostDb = [LMPref(@"LMVolumeBoost", @"18") doubleValue];     /* Settings > Audio > Volume Boost */
        e = lm_engine_open(readStream, s, "mpegts", &opt);
        if (!e)
            why = [s error] ? [s error] : @"The stream couldn't be read";
    }
    [self performSelectorOnMainThread:@selector(opened:) withObject:
     [NSArray arrayWithObjects:[NSValue valueWithPointer:e], s ? (id)s : (id)[NSNull null], why ? why : @"",
      [NSNumber numberWithInt:gen], [NSNumber numberWithDouble:at], nil] waitUntilDone:NO];
    [pool release];
}

- (void)closeEngine
{
    lm_engine *e = engine;
    [video setEngine:NULL];
    engine = NULL;
    [stream cancel];
    if (e)
        lm_engine_close(e);
    [stream release];
    stream = nil;
}

- (void)open:(double)at
{
    [self closeEngine];
    opening = YES;
    posBaseKnown = NO;
    lastPos = at;
    generation++;
    stateL.string = @"Loading…";
    stateL.hidden = NO;
    [NSThread detachNewThreadSelector:@selector(openThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:[NSNumber numberWithDouble:at], [NSNumber numberWithInt:generation], nil]];
}

- (void)opened:(NSArray *)a
{
    lm_engine *e = [[a objectAtIndex:0] pointerValue];
    id s = [a objectAtIndex:1];
    int gen = [[a objectAtIndex:3] intValue];
    if (gen != generation || closed) {          /* a newer seek, or we've stopped */
        if ([s isKindOfClass:[LMStream class]])
            [(LMStream *)s cancel];
        if (e)
            lm_engine_close(e);
        return;
    }
    opening = NO;
    if (!e) {
        NSLog(@"Lumina: can't play %@: %@", [entry title], [a objectAtIndex:2]);
        if ([delegate respondsToSelector:@selector(playerProblem:entry:)])
            [delegate playerProblem:[a objectAtIndex:2] entry:entry];
        stateL.string = [a objectAtIndex:2];
        [self performSelector:@selector(stop) withObject:nil afterDelay:4];
        return;
    }
    stream = [s retain];
    engine = e;
    lm_engine_start(e);
    if (together && remotePausedKnown && remotePaused)
        lm_engine_pause(e, 1);                 /* the room is paused */
    [video setEngine:e];
    stateL.hidden = YES;
    seeking = NO;
    mark.hidden = YES;
    [self performSelector:@selector(logPosition:) withObject:@"2 s after opening" afterDelay:2.0];
}

- (void)logPosition:(NSString *)when
{
    NSLog(@"Lumina: position %@ %@ (stream offset %.1f, base %.1f)", when, timeString([self position]), [playback offset], posBase);
}

- (double)position
{
    lm_engine *e = engine;
    double c = e ? lm_engine_clock(e) : -1;
    if (c < 0)
        return lastPos;
    if (!posBaseKnown) {
        /* Plex's transcoder stamps its output 10 s late (measured 2026-12-15: a stream from
           0 starts at 10.0, from 300 at 310.0, from 700 at 710.0). Taken as movie time it
           put the position, the bar, the resume point and every seek 10 s ahead, and each
           seek, measured from there, landed 10 s further still. */
        double d = c - [playback offset];
        if (d > 5 && d < 15)
            posBase = -10;
        else if (fabs(d) <= 5)
            posBase = 0;
        else
            posBase = [playback offset] - c;
        posBaseKnown = YES;
    }
    lastPos = c + posBase;
    return lastPos;
}

/* ---- the overlay ---- */

/* ---- the Desktop skin's bar (Plex Web's player, measured from the user's screenshots): a slim
   dark bar along the bottom, the progress line on its top edge, title / episode / time at the
   left, previous, back, play, forward, next and stop in the middle, subtitles, quality, queue
   and settings at the right; a round "<" at the top left. Fixed point sizes (not scaled). ---- */

- (void)layoutDeskBar
{
    double W = root.bounds.size.width, H = root.bounds.size.height, BH = 76, sz = 40, cx = W / 2, y = 38;
    int i;
    int mid[6] = { 2, 3, 4, 5, 6, 7 }, right[4] = { 9, 8, 1, 0 };     /* settings, queue, quality, subtitles */
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    shade.contents = nil;
    shade.backgroundColor = LMGrey(0.06, 0.96);
    shade.frame = CGRectMake(0, 0, W, BH);
    track.frame = CGRectMake(0, BH - 3, W, 5);
    track.backgroundColor = LMGrey(1, 0.22);
    bar.backgroundColor = LMAccent();
    knob.bounds = CGRectMake(0, 0, 13, 13);
    knob.cornerRadius = 6.5;
    ghost.bounds = CGRectMake(0, 0, 13, 13);
    ghost.cornerRadius = 6.5;
    stepL.bounds = CGRectMake(0, 0, 90, 26);
    stepL.fontSize = 14;
    stepL.backgroundColor = LMGrey(0.12, 0.95);
    stepL.cornerRadius = 4;
    titleL.fontSize = 16;
    titleL.font = (CFTypeRef)[NSFont boldSystemFontOfSize:16];
    titleL.frame = CGRectMake(24, 40, W * 0.32, 22);
    subL.fontSize = 13;
    subL.frame = CGRectMake(24, 22, W * 0.32, 18);
    timeL.fontSize = 13;
    timeL.frame = CGRectMake(24, 5, 260, 17);
    durL.hidden = YES;
    clockL.string = @"";
    for (i = 0; i < 6; i++) {                            /* the middle cluster */
        NSArray *b = [buttons objectAtIndex:mid[i]];
        double x = cx - 3 * (sz + 8) + i * (sz + 8);
        ((CALayer *)[b objectAtIndex:0]).frame = CGRectMake(x, y - sz / 2, sz, sz);
        ((CALayer *)[b objectAtIndex:0]).cornerRadius = sz / 2;
        ((CALayer *)[b objectAtIndex:1]).bounds = CGRectMake(0, 0, 22, 22);
        ((CALayer *)[b objectAtIndex:1]).position = CGPointMake(x + sz / 2, y);
    }
    for (i = 0; i < 4; i++) {                            /* the right cluster */
        NSArray *b = [buttons objectAtIndex:right[i]];
        double x = W - 24 - sz - i * (sz + 8);
        ((CALayer *)[b objectAtIndex:0]).frame = CGRectMake(x, y - sz / 2, sz, sz);
        ((CALayer *)[b objectAtIndex:0]).cornerRadius = sz / 2;
        ((CALayer *)[b objectAtIndex:1]).bounds = CGRectMake(0, 0, 22, 22);
        ((CALayer *)[b objectAtIndex:1]).position = CGPointMake(x + sz / 2, y);
    }
    if (!deskBack) {                                     /* the round "<" at the top left */
        CGImageRef im = LMDeskArrowButton(40, NO, 0.18);
        deskBack = [[CALayer layer] retain];
        deskBack.anchorPoint = CGPointMake(0, 0);
        deskBack.contents = (id)im;
        if (im) CGImageRelease(im);
        [root addSublayer:deskBack];
        {
            NSArray *old = barLayers;
            barLayers = [[old arrayByAddingObject:deskBack] retain];
            [old release];
        }
    }
    deskBack.frame = CGRectMake(24, H - 24 - 40, 40, 40);
    [CATransaction commit];
}

- (int)deskButtonAt:(CGPoint)p
{
    int i;
    for (i = 0; i < (int)[buttons count]; i++) {
        CALayer *bg = [[buttons objectAtIndex:i] objectAtIndex:0];
        if (!bg.hidden && CGRectContainsPoint(CGRectInset(bg.frame, -3, -3), p))
            return i;
    }
    return -1;
}

/* a click on a bar button does what Return does on it */
- (void)clickButton:(int)b
{
    osdActive = YES;
    skipFocus = NO;
    osdFocus = b;
    [self performAction:LMActSelect];
    if (!menuOpen && !closed) {
        osdActive = NO;
        [self layoutButtons];
    }
}

/* the page rows (subtitles, quality, queue, settings): the row under a point, or -1 */
- (BOOL)pageRowAt:(CGPoint)p side:(int *)side index:(int *)idx
{
    int sd, i;
    for (sd = 0; sd < 2; sd++) {
        NSArray *rowsL = sd ? pageRowsR : pageRowsL;
        for (i = 0; i < (int)[rowsL count]; i++) {
            CALayer *bg = [[rowsL objectAtIndex:i] objectAtIndex:0];
            if (!bg.hidden && CGRectContainsPoint(bg.frame, p)) {
                *side = sd;
                *idx = (sd ? pageOffR : pageOffL) + i;
                return YES;
            }
        }
    }
    return NO;
}

- (void)pageHoverAt:(CGPoint)p
{
    int sd, idx;
    BOOL two = [pageKind isEqual:@"settings"];
    if (![self pageRowAt:p side:&sd index:&idx])
        return;
    if (!two) {
        if (idx != pageFocusL) { pageFocusL = idx; [self layoutPage]; }
    } else if (sd == 0) {
        if (idx != pageFocusL || pageCol != 0) { pageFocusL = idx; pageFocusR = 0; pageOffR = 0; pageCol = 0; [self refreshSettingsRight]; [self layoutPage]; }
    } else if (idx != pageFocusR || pageCol != 1) {
        pageFocusR = idx;
        pageCol = 1;
        [self layoutPage];
    }
}

- (void)pageClickAt:(CGPoint)p
{
    int sd, idx;
    BOOL two = [pageKind isEqual:@"settings"];
    if (![self pageRowAt:p side:&sd index:&idx]) {
        [self closePage];                              /* a click on the empty slate closes it */
        return;
    }
    if (!two) {
        pageFocusL = idx;
        [self pageChoose];
    } else if (sd == 0) {
        pageFocusL = idx;
        pageFocusR = 0;
        pageOffR = 0;
        pageCol = 0;
        [self refreshSettingsRight];
        [self layoutPage];
    } else {
        pageCol = 1;
        pageFocusR = idx;
        [self pageChoose];
    }
}

- (void)layoutButtons
{
    int i;
    lm_engine *e = engine;
    BOOL pillOn = !osdActive || skipFocus;   /* the Skip button is white when Return would press it */
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    skipBg.backgroundColor = pillOn ? LMGrey(1, 1) : LMGrey(0.1, 0.75);
    skipL.foregroundColor = pillOn ? LMGrey(0.08, 1) : LMGrey(1, 1);
    for (i = 0; i < (int)[buttons count]; i++) {
        NSArray *b = [buttons objectAtIndex:i];
        NSString *what = [b objectAtIndex:2];
        BOOL on = osdActive && !skipFocus && i == osdFocus;
        double c = on ? 0.1 : 1;
        CGImageRef img;
        if ([what isEqual:@"play"])
            what = e && !lm_engine_paused(e) ? @"pause" : @"play";
        if ([what isEqual:@"quality"])
            what = [NSString stringWithFormat:@"text:%@", [playback quality].height >= 720 ? @"HD" : @"SD"];
        img = LMIconImage(what, desk ? 22 : (int)(34 * k), c, c, on ? 0.12 : 1,
                          live && ([what isEqual:@"rew"] || [what isEqual:@"ff"] || [what isEqual:@"prev"] || [what isEqual:@"next"]) ? 0.3 : 1);   /* dimmed: no skipping on live TV */
        ((CALayer *)[b objectAtIndex:0]).backgroundColor = on ? LMGrey(1, 1) : LMGrey(1, desk && i == deskHover ? 0.16 : 0);
        ((CALayer *)[b objectAtIndex:1]).contents = (id)img;
        CGImageRelease(img);
    }
    [CATransaction commit];
}

/* the title and the line under it, as Plex HTPC writes them:
   "Parents · S6 E8 · 2026-12-09 · 21 min" or "2021 · TV-PG · 1h 28m" */
- (void)setTitles
{
    PKItem *it = [entry item];
    if (live) {
        titleL.string = [it title];
        subL.string = [it string:@"luminaProgram"] ? [NSString stringWithFormat:@"Now: %@", [it string:@"luminaProgram"]] : @"Live TV";
        return;
    }
    NSMutableArray *bits = [NSMutableArray array];
    double mins = [it number:@"duration"] / 60000.0;
    NSString *len = mins >= 60 ? [NSString stringWithFormat:@"%dh %dm", (int)mins / 60, (int)mins % 60]
                               : [NSString stringWithFormat:@"%d min", (int)(mins + 0.5)];
    if ([[it typeName] isEqual:@"episode"]) {
        titleL.string = [it string:@"grandparentTitle"] ? [it string:@"grandparentTitle"] : [entry title];
        if ([it title]) [bits addObject:[it title]];
        [bits addObject:[NSString stringWithFormat:@"S%d E%d", [it parentIndex], [it index]]];
        if ([it string:@"originallyAvailableAt"]) [bits addObject:[it string:@"originallyAvailableAt"]];
    } else {
        titleL.string = [it title] ? [it title] : [entry title];
        if ([it year]) [bits addObject:[NSString stringWithFormat:@"%d", [it year]]];
        if ([it string:@"contentRating"]) [bits addObject:[it string:@"contentRating"]];
    }
    if (mins > 0) [bits addObject:len];
    subL.string = [bits componentsJoinedByString:@"  \u00b7  "];
}

static NSString *stepText(double s)
{
    double a = fabs(s);
    return [NSString stringWithFormat:@"%@%@", s < 0 ? @"\u2212" : @"+",
            a < 60 ? [NSString stringWithFormat:@"%d s", (int)(a + 0.5)] : [NSString stringWithFormat:@"%d:%02d", (int)(a + 0.5) / 60, (int)(a + 0.5) % 60]];
}

/* the scrubber and times: every drawn frame while the bar shows (smooth), and each tick */
- (void)updateScrubber
{
    if (live) {                     /* a channel: "LIVE", no track */
        [CATransaction begin];
        [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
        track.hidden = YES; bar.hidden = YES; knob.hidden = YES; ghost.hidden = YES; stepL.hidden = YES;
        timeL.string = @"\u25CF LIVE";
        timeL.foregroundColor = LMAccent();
        durL.string = @"";
        [CATransaction commit];
        return;
    }
    double dur = [playback duration], pos = [self position], W = track.bounds.size.width;
    double x0 = track.frame.origin.x, y = track.frame.origin.y + track.frame.size.height / 2;
    double px = dur > 0 ? W * MAX(0, MIN(1, pos / dur)) : 0;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    bar.frame = CGRectMake(x0, track.frame.origin.y, px, track.frame.size.height);
    knob.position = CGPointMake(x0 + px, y);
    if (seeking && dur > 0 && fabs(seekTarget - pos) >= 1) {
        double gx = x0 + W * MAX(0, MIN(1, seekTarget / dur));
        ghost.position = CGPointMake(gx, y);
        ghost.hidden = NO;
        stepL.position = CGPointMake(MAX(x0 + 130 * k, MIN(x0 + W - 130 * k, gx)), y + 18 * k);
        stepL.string = [NSString stringWithFormat:@"%@  \u00b7  %@", stepText(seekTarget - pos), timeString(seekTarget)];
        stepL.hidden = NO;
        timeL.string = timeString(seekTarget);
    } else {
        ghost.hidden = YES;
        if (desk && deskHoverX >= 0 && dur > 0 && !menuOpen) {          /* the time under the mouse, over the scrubber */
            double f = MAX(0, MIN(1, (deskHoverX - x0) / track.frame.size.width));
            stepL.string = timeString(f * dur);
            stepL.position = CGPointMake(MAX(x0 + 40, MIN(x0 + W - 40, deskHoverX)), y + 16);
            stepL.hidden = NO;
        } else
            stepL.hidden = YES;
        timeL.string = timeString(pos);
    }
    durL.string = dur > 0 ? timeString(dur) : @"";
    if (dur > 0 && [LMPref(@"LMShowEndTime", @"Off") isEqual:@"On"] && [LMClockString() length]) {
        NSCalendarDate *end = [NSCalendarDate dateWithTimeIntervalSinceNow:MAX(0, dur - pos)];
        int h = [end hourOfDay] % 12;
        BOOL h24 = [LMPref(@"LMTimeFormat", @"12") isEqual:@"24"];
        durL.string = [NSString stringWithFormat:@"Ends at %@   %@", h24 ? [NSString stringWithFormat:@"%d:%02d", [end hourOfDay], [end minuteOfHour]]
                       : [NSString stringWithFormat:@"%d:%02d %@", h ? h : 12, [end minuteOfHour], [end hourOfDay] < 12 ? @"AM" : @"PM"],
                       timeString(dur)];
    }
    if (desk) {                                    /* "1:02 / 36:42" under the title, as Plex Web */
        timeL.string = [NSString stringWithFormat:@"%@ / %@", timeL.string, dur > 0 ? timeString(dur) : @""];
        durL.string = @"";
    }
    [CATransaction commit];
}

- (void)overlayWillDraw
{
    if (overlayShown && !menuOpen)
        [self updateScrubber];
}

- (void)tickClock
{
    clockL.string = desk ? @"" : LMClockString();
}

- (void)showOverlay
{
    lastInput = [NSDate timeIntervalSinceReferenceDate];
    if (overlayShown)
        return;
    overlayShown = YES;
    [self orderOverlayIn];
    [self setBarHidden:NO];
    [self tickClock];
    [NSCursor setHiddenUntilMouseMoves:!LMMouseEnabled()];
    [self layoutButtons];
    [self updateScrubber];
}

- (void)uiTick:(NSTimer *)t
{
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    double dur = [playback duration], pos = [self position], W = track.bounds.size.width;
    lm_engine *e = engine;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    (void)W; (void)dur;
    if (together) {                            /* where we are, for the room */
        BOOL up = e && !opening && !seeking && !lm_engine_buffering(e);
        [together setPaused:e ? (lm_engine_paused(e) != 0) : (remotePausedKnown && remotePaused)
                   position:seeking ? seekTarget : pos ready:up];
        if (up && !togetherLive) {             /* our first state goes out as a change: the */
            togetherLive = YES;                /* room takes it rather than pausing us */
            [together notePlayPause];
        }
    }
    if (e && !opening && togetherNoteUntil > now) {
        stateL.string = togetherNote;
        stateL.hidden = NO;
    } else if (e && !opening) {
        if (lm_engine_paused(e)) {
            stateL.string = @"Paused";
            stateL.hidden = NO;
        } else if (lm_engine_buffering(e)) {
            stateL.string = @"Buffering…";
            stateL.hidden = NO;
        } else {
            stateL.hidden = YES;
        }
    }
    [CATransaction commit];
    /* the overlay fades when idle (unless paused, seeking or in the menu) */
    if (overlayShown && now - lastInput > OVERLAY_IDLE && !seeking && !menuOpen && e && !lm_engine_paused(e) && !opening) {
        overlayShown = NO;
        osdActive = NO;
        if ([self extrasShown])
            [self setBarHidden:YES];             /* Skip / Up Next stay; the bar goes */
        else {
            /* off the screen, not just transparent: a transparent window over the OpenGL view
               is composited every frame and halved the display loop (36 vs 62 per second on
               the quad, 31% vs 1% of frames dropped) */
            [self overlayOff];
        }
        if (!LMMouseEnabled() || YES)
            [NSCursor setHiddenUntilMouseMoves:YES];
    }
    if (!overlayShown && ![self extrasShown] && [self overlayIsOn] && !menuOpen)
        [self overlayOff];                              /* Skip / Up Next gone: off the screen */
    if (overlayShown) {
        [self updateScrubber];
        if ((int)now % 10 == 0)
            [self tickClock];
    }
    [video overlayChanged];                             /* times, countdowns: redraw (4 a second) */
    [self tvTick:pos now:now];
    /* keep the display awake while playing */
    if (e && !lm_engine_paused(e) && (int)now % 30 == 0)
        UpdateSystemActivity(UsrActivity);
    /* timeline every 10 s (the report waits on the network: a worker thread) */
    if (e && lm_engine_started(e) && !opening && now - lastReportSpawn >= 10) {
        NSString *state = lm_engine_paused(e) ? @"paused" : (lm_engine_buffering(e) ? @"buffering" : @"playing");
        lastReportSpawn = now;
        [NSThread detachNewThreadSelector:@selector(reportThread:) toTarget:self
                               withObject:[NSArray arrayWithObjects:state, [NSNumber numberWithDouble:pos], [NSNumber numberWithBool:NO], nil]];
    }
    if (e && now - lastStatsLog >= 15) {
        lastStatsLog = now;
        char st[256];
        lm_engine_stats(e, st, sizeof st);
        NSLog(@"Lumina: playback at %@: %s; display %ld ticks, %ld draws", timeString(pos), st, video->ticks, video->draws);
    }
    /* last: these close the engine, so nothing after them may use `e` */
    if (wantNext && !closed) {
        [self playNext];
        return;
    }
    if (e && lm_engine_finished(e) && !closed && nextEntry && [self isTrailer]) {
        [self playNext];                  /* trailers run straight on, no countdown */
        return;
    }
    if (e && lm_engine_finished(e) && !closed && nextEntry && autoplayOn()) {
        if (!finishedWait) {              /* the end: Up Next, counting down over the last frame */
            finishedWait = YES;
            upDismissed = NO;
            [self showUpNext:[LMPref(@"LMAutoplaySeconds", @"10") doubleValue]];
        }
        return;
    }
    if (e && lm_engine_finished(e) && !closed) {
        char st[256];
        lm_engine_stats(e, st, sizeof st);
        NSLog(@"Lumina: finished %@: %s", [entry title], st);
        [self stop];
        return;
    }
    if (seeking && now - lastInput > SEEK_SETTLE && !opening && !closed) {
        if (e) {
            char st[256];
            lm_engine_stats(e, st, sizeof st);
            NSLog(@"Lumina: seek to %@ from %@ (%s; display %ld ticks, %ld draws)", timeString(seekTarget), timeString([self position]), st, video->ticks, video->draws);
        }
        if (together && !remoteSeek)
            [together noteSeek];    /* ours: the room follows */
        remoteSeek = NO;
        lastSyncSeek = now;
        [self open:seekTarget];     /* the seek is carried out once the buttons rest */
        seeking = YES;              /* stays marked until the new stream plays */
    }
}

- (void)reportThread:(NSArray *)a
{
    NSAutoreleasePool *pool;
    if (live)
        return;                     /* not one of your server's items */
    pool = [[NSAutoreleasePool alloc] init];
    @synchronized(playback) {
        [playback report:[a objectAtIndex:0] time:[[a objectAtIndex:1] doubleValue] force:[[a objectAtIndex:2] boolValue]];
    }
    [pool release];
}

/* ---- pages: Plex HTPC's full-screen lists and its two-pane Settings ---- */

static NSDictionary *row(NSString *title, NSString *value, NSString *what, id data, BOOL checked)
{
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObjectsAndKeys:title, @"title", nil];
    if (value) [d setObject:value forKey:@"value"];
    if (what) [d setObject:what forKey:@"do"];
    if (data) [d setObject:data forKey:@"data"];
    if (checked) [d setObject:[NSNumber numberWithBool:YES] forKey:@"checked"];
    return d;
}

static NSDictionary *selectedOf(NSArray *a)
{
    NSEnumerator *e = [a objectEnumerator];
    NSDictionary *d;
    while ((d = [e nextObject]))
        if ([[d objectForKey:@"selected"] boolValue])
            return d;
    return nil;
}

- (NSString *)qualityTitle
{
    return [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"LMQuality"]
        ? [LMChosenQuality() objectForKey:@"title"]
        : [NSString stringWithFormat:@"Recommended (%@)", [LMRecommendedQuality() objectForKey:@"title"]];
}

- (NSArray *)qualityRows
{
    NSMutableArray *r = [NSMutableArray array];
    NSArray *all = LMQualityChoices();
    BOOL own = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"LMQuality"] != nil;
    int i;
    [r addObject:row([NSString stringWithFormat:@"Recommended (%@)", [LMRecommendedQuality() objectForKey:@"title"]], nil,
                     @"quality", [NSNull null], !own)];
    for (i = 0; i < (int)[all count]; i++)
        [r addObject:row([[all objectAtIndex:i] objectForKey:@"title"], nil, @"quality", [all objectAtIndex:i],
                         own && [[all objectAtIndex:i] isEqual:LMChosenQuality()])];
    return r;
}

- (NSArray *)languageRows
{
    NSArray *subs = [[playback streams] objectForKey:@"subs"];
    NSMutableArray *r = [NSMutableArray array];
    NSEnumerator *e = [subs objectEnumerator];
    NSDictionary *d, *on = selectedOf(subs);
    [r addObject:row(@"Off", nil, @"sub", [NSNull null], on == nil)];
    while ((d = [e nextObject]))
        [r addObject:row([d objectForKey:@"title"], nil, @"sub", d, d == on)];
    return r;
}

- (NSArray *)audioRows
{
    NSArray *audio = [[playback streams] objectForKey:@"audio"];
    NSMutableArray *r = [NSMutableArray array];
    NSEnumerator *e = [audio objectEnumerator];
    NSDictionary *d;
    while ((d = [e nextObject]))
        [r addObject:row([d objectForKey:@"title"], nil, @"audio", d, [[d objectForKey:@"selected"] boolValue])];
    return r;
}

- (NSArray *)chapterRows
{
    NSArray *ch = [[playback streams] objectForKey:@"chapters"];
    NSMutableArray *r = [NSMutableArray array];
    double pos = [self position];
    int i, cur = -1;
    for (i = 0; i < (int)[ch count]; i++)
        if ([[[ch objectAtIndex:i] objectForKey:@"start"] doubleValue] <= pos + 1)
            cur = i;
    for (i = 0; i < (int)[ch count]; i++) {
        NSDictionary *c = [ch objectAtIndex:i];
        [r addObject:row([c objectForKey:@"title"], timeString([[c objectForKey:@"start"] doubleValue]), @"chapter",
                         [c objectForKey:@"start"], i == cur)];
    }
    return r;
}

- (NSArray *)queueRows
{
    NSMutableArray *r = [NSMutableArray array], *all = [NSMutableArray array];
    NSEnumerator *e;
    LMEntry *x;
    if ([queue count])
        [all addObjectsFromArray:queue];
    else if (nextEntry)
        [all addObject:nextEntry];
    e = [all objectEnumerator];
    while ((x = [e nextObject])) {
        PKItem *it = [x item];
        NSString *t = [[it typeName] isEqual:@"episode"]
            ? [NSString stringWithFormat:@"S%d E%d  ·  %@", [it parentIndex], [it index], [it title]] : [x title];
        [r addObject:row(t, nil, @"queueItem", x, NO)];
    }
    if (![r count])
        [r addObject:row(@"Nothing plays after this", nil, nil, nil, NO)];
    return r;
}

/* the stats as rows (ours: Plex shows "Playback Information" as an overlay) */
- (NSArray *)infoRows
{
    lm_engine *e = engine;
    char st[256];
    NSMutableArray *r = [NSMutableArray array];
    NSArray *media = [[[entry item] dictionary] objectForKey:@"Media"];
    NSDictionary *m = [media isKindOfClass:[NSArray class]] && [media count] ? [media objectAtIndex:0] : nil;
    LMQuality q = [playback quality];
    if (m)
        [r addObject:row(@"Source", [NSString stringWithFormat:@"%@ %@, %@", [m objectForKey:@"videoResolution"] ? [m objectForKey:@"videoResolution"] : @"",
                                     [[m objectForKey:@"videoCodec"] uppercaseString] ? [[m objectForKey:@"videoCodec"] uppercaseString] : @"",
                                     [m objectForKey:@"videoFrameRate"] ? [m objectForKey:@"videoFrameRate"] : @""], nil, nil, NO)];
    if (e && lm_engine_started(e))
        [r addObject:row(@"Playing", [NSString stringWithFormat:@"%dx%d H.264 (converted by the server)", lm_engine_width(e), lm_engine_height(e)], nil, nil, NO)];
    [r addObject:row(@"Limit", [NSString stringWithFormat:@"%dp, %.1f Mbps, %@", q.height, q.kbps / 1000.0,
                                LMFrameRateCapped() ? @"up to 30 fps" : @"original frame rate"], nil, nil, NO)];
    if (e) {
        int shown = 0, dropped = 0, cpu = 0;
        char *p;
        lm_engine_stats(e, st, sizeof st);
        if ((p = strstr(st, "shown="))) sscanf(p, "shown=%d dropped=%d", &shown, &dropped);
        if ((p = strstr(st, "cpu="))) sscanf(p, "cpu=%d", &cpu);
        [r addObject:row(@"Frames", [NSString stringWithFormat:@"%d shown, %d dropped (%.1f%%)", shown, dropped,
                                     shown + dropped ? 100.0 * dropped / (shown + dropped) : 0.0], nil, nil, NO)];
        [r addObject:row(@"CPU", [NSString stringWithFormat:@"%d%%", cpu], nil, nil, NO)];
    }
    return r;
}

/* Settings (the ⋮ button): categories at the left, their rows at the right */
- (NSArray *)settingsLeft
{
    NSMutableArray *r = [NSMutableArray array];
    NSDictionary *s = [playback streams], *sub = selectedOf([s objectForKey:@"subs"]), *au = selectedOf([s objectForKey:@"audio"]);
    [r addObject:row(@"Video Quality", [self qualityTitle], @"cat", @"quality", NO)];
    [r addObject:row(@"Audio", au ? [au objectForKey:@"title"] : nil, @"cat", @"audio", NO)];
    [r addObject:row(@"Subtitles", sub ? [sub objectForKey:@"title"] : @"Off", @"cat", @"subs", NO)];
    if ([[s objectForKey:@"chapters"] count])
        [r addObject:row(@"Chapters", nil, @"cat", @"chapters", NO)];
    [r addObject:row(@"Playback Options", nil, @"cat", @"options", NO)];
    [r addObject:row(@"Playback Information", nil, @"cat", @"info", NO)];
    return r;
}

- (NSArray *)settingsRightFor:(NSString *)cat
{
    if ([cat isEqual:@"quality"]) return [self qualityRows];
    if ([cat isEqual:@"chapters"]) return [self chapterRows];
    if ([cat isEqual:@"info"]) return [self infoRows];
    if ([cat isEqual:@"audio"]) {
        NSMutableArray *r = [NSMutableArray arrayWithArray:[self audioRows]];
        [r addObject:row(@"Surround Passthrough (alpha)", LMPassthroughOn() ? @"On" : @"Off", @"passthrough", nil, NO)];
        return r;
    }
    if ([cat isEqual:@"subs"]) {
        NSDictionary *sub = selectedOf([[playback streams] objectForKey:@"subs"]);
        int sz = (int)[[NSUserDefaults standardUserDefaults] integerForKey:@"LMSubtitleSize"];
        return [NSArray arrayWithObjects:
                row(@"Language", sub ? [sub objectForKey:@"title"] : @"Off", @"openLanguage", nil, NO),
                row(@"Subtitle Size", LMSubtitleSizeName(sz > 0 ? sz : 100), @"size", nil, NO), nil];
    }
    if ([cat isEqual:@"options"])
        return [NSArray arrayWithObjects:
                row(@"Skip Intro", LMPref(@"LMSkipIntro", @"Manual"), @"cycle", @"LMSkipIntro", NO),
                row(@"Skip Credits", LMPref(@"LMSkipCredits", @"Manual"), @"cycle", @"LMSkipCredits", NO),
                row(@"Autoplay Next Episode", autoplayOn() ? @"On" : @"Off", @"autoplay", nil, NO),
                row(@"Frame Rate", LMFrameRateCapped() ? @"Up to 30 fps" : @"Original", @"framerate", nil, NO), nil];
    return [NSArray array];
}

/* the Desktop skin's pages (subtitles, quality, queue, settings): a card in the middle of the dimmed
   picture, like the app's dialogs: a title, rows with the focused one's text in amber, a tick for
   the chosen one; Settings has its categories at the left and their choices at the right */
- (void)layoutDeskPage
{
    double W = root.bounds.size.width, H = root.bounds.size.height, rowH = 46, bh = 40, pad = 30;
    BOOL two = [pageKind isEqual:@"settings"];
    int side, i, maxRows = 10, shown = 0;
    double lw = two ? 290 : 440, rw = 420, cw, ch, cx, cy, rowsTop;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    pageL.hidden = !menuOpen;
    pageL.contents = nil;
    pageL.backgroundColor = LMGrey(0.04, 0.74);
    for (side = 0; side < (two ? 2 : 1); side++) {
        int n = (int)[(side ? pageRight : pageLeft) count];
        shown = MAX(shown, MIN(maxRows, n));
    }
    cw = pad * 2 + lw + (two ? 16 + rw : 0);
    ch = pad + 28 + 18 + MAX(1, shown) * rowH + pad - 6;
    cx = floor((W - cw) / 2);
    cy = floor((H - ch) / 2);
    pagePane.hidden = NO;
    pagePane.backgroundColor = LMDeskPanel();
    pagePane.cornerRadius = 6;
    pagePane.frame = CGRectMake(cx, cy, cw, ch);
    pagePane.zPosition = 1;
    pageTitle.hidden = YES;                                           /* the HTPC's big centred title */
    if (!deskTitle) {
        deskTitle = [LMDeskLabel(22, YES, 0.98) retain];
        deskTitle.zPosition = 5;
        [pageL addSublayer:deskTitle];
    }
    deskTitle.hidden = NO;
    deskTitle.string = pageTitle.string;
    deskTitle.frame = CGRectMake(cx + pad, cy + ch - pad - 26, cw - pad * 2, 28);
    rowsTop = cy + ch - pad - 28 - 18;
    for (side = 0; side < 2; side++) {
        NSArray *rowsL = side ? pageRowsR : pageRowsL, *items = side ? pageRight : pageLeft;
        int focus = side ? pageFocusR : pageFocusL, *off = side ? &pageOffR : &pageOffL;
        double x = cx + pad + (side ? lw + 16 : 0), w = side ? rw : lw;
        BOOL active = !two || pageCol == side;
        if (focus < *off) *off = focus;
        if (focus >= *off + maxRows) *off = focus - maxRows + 1;
        for (i = 0; i < 10; i++) {
            NSArray *L = [rowsL objectAtIndex:i];
            CALayer *bg = [L objectAtIndex:0], *ic = [L objectAtIndex:3];
            CATextLayer *t = [L objectAtIndex:1], *v = [L objectAtIndex:2];
            int idx = *off + i;
            BOOL show = (!side || two) && idx < (int)[items count], on, sel;
            NSDictionary *d = show ? [items objectAtIndex:idx] : nil;
            double y = rowsTop - (i + 1) * rowH + (rowH - bh);
            bg.hidden = t.hidden = v.hidden = ic.hidden = !show;
            bg.zPosition = 3;
            t.zPosition = v.zPosition = ic.zPosition = 4;
            if (!show)
                continue;
            on = idx == focus && active;
            sel = two && side == 0 && idx == focus;                     /* the category on show */
            bg.frame = CGRectMake(x, y, w, bh);
            bg.cornerRadius = 4;
            bg.backgroundColor = LMGrey(1, on ? 0.14 : (sel ? 0.1 : 0.05));
            t.string = [d objectForKey:@"title"];
            v.string = [d objectForKey:@"value"] ? [d objectForKey:@"value"] : @"";
            t.fontSize = v.fontSize = 15;
            t.foregroundColor = on || sel ? LMAccent() : LMGrey(0.95, [d objectForKey:@"do"] || side == 0 ? 1 : 0.7);
            v.foregroundColor = LMGrey(0.7, 1);
            t.alignmentMode = kCAAlignmentLeft;
            t.frame = CGRectMake(x + 16, y, w * 0.6, bh);
            if ([v.string length]) {
                v.alignmentMode = kCAAlignmentRight;
                v.frame = CGRectMake(x + w * 0.4, y, w * 0.6 - 16 - (side == 0 ? 22 : 0), bh);
            } else
                v.frame = CGRectZero;
            {
                NSString *icon = [[d objectForKey:@"checked"] boolValue] ? @"tick" : (two && side == 0 ? @"chevron" : nil);
                CGImageRef img = icon ? LMIconImage(icon, 18, 0.898, 0.627, 0.051, 1) : NULL;
                ic.bounds = CGRectMake(0, 0, 18, 18);
                ic.contents = (id)img;
                ic.position = CGPointMake(x + w - 22, y + bh / 2);
                if (img) CGImageRelease(img);
            }
        }
    }
    [CATransaction commit];
    [video overlayChanged];
}

- (void)layoutPage
{
    double W = root.bounds.size.width, H = root.bounds.size.height, rowH = 64 * k, bh = 50 * k;
    if (desk) {
        [self layoutDeskPage];
        return;
    }
    BOOL two = [pageKind isEqual:@"settings"];
    int side, i, maxRows = 10;
    [CATransaction begin];
    [CATransaction setValue:(id)kCFBooleanTrue forKey:kCATransactionDisableActions];
    pageL.hidden = !menuOpen;
    pagePane.hidden = !two;
    if (two) {
        double total = 1420 * k, x0 = (W - total) / 2;
        pagePane.frame = CGRectMake(x0 + 670 * k, H - 985 * k, 750 * k, 715 * k);   /* from just above the first row */
    }
    for (side = 0; side < 2; side++) {
        NSArray *rowsL = side ? pageRowsR : pageRowsL, *items = side ? pageRight : pageLeft;
        int focus = side ? pageFocusR : pageFocusL, *off = side ? &pageOffR : &pageOffL;
        double x, w;
        BOOL active = !two || pageCol == side;
        if (two) {
            double x0 = (W - 1420 * k) / 2;
            x = side ? x0 + 670 * k + 16 * k : x0;
            w = side ? 718 * k : 660 * k;
        } else {
            w = 760 * k;
            x = (W - w) / 2;
        }
        if (focus < *off) *off = focus;
        if (focus >= *off + maxRows) *off = focus - maxRows + 1;
        for (i = 0; i < 10; i++) {
            NSArray *L = [rowsL objectAtIndex:i];
            CALayer *bg = [L objectAtIndex:0], *ic = [L objectAtIndex:3];
            CATextLayer *t = [L objectAtIndex:1], *v = [L objectAtIndex:2];
            int idx = *off + i;
            BOOL show = (!side || two) && idx < (int)[items count], on;
            NSDictionary *d = show ? [items objectAtIndex:idx] : nil;
            double top = (two ? 285 : 300) * k + i * rowH, y = H - top - bh;
            bg.hidden = t.hidden = v.hidden = ic.hidden = !show;
            if (!show)
                continue;
            on = idx == focus && (active || (two && side == 0));
            bg.frame = CGRectMake(x, y, w, bh);
            bg.backgroundColor = idx == focus && active ? LMGrey(1, 1) : LMGrey(1, two && side == 0 && idx == focus ? 0.22 : 0.07);
            on = idx == focus && active;
            t.string = [d objectForKey:@"title"];
            v.string = [d objectForKey:@"value"] ? [d objectForKey:@"value"] : @"";
            t.foregroundColor = v.foregroundColor = LMGrey(on ? 0.1 : 0.9, [d objectForKey:@"do"] || side == 0 ? 1 : 0.75);
            if (two || [d objectForKey:@"value"]) {
                t.alignmentMode = kCAAlignmentLeft;
                t.frame = CGRectMake(x + 26 * k, y, w * 0.55, bh);
                v.frame = CGRectMake(x + w * 0.35, y, w * 0.65 - 26 * k - (side == 0 && on ? 40 * k : 0), bh);
            } else {
                t.alignmentMode = kCAAlignmentCenter;    /* a single list: centred, the tick at the right */
                t.frame = CGRectMake(x, y, w, bh);
                v.frame = CGRectZero;
            }
            {   /* a tick for the chosen one; a chevron on the focused category */
                NSString *icon = [[d objectForKey:@"checked"] boolValue] ? @"tick" : (two && side == 0 && on ? @"chevron" : nil);
                CGImageRef img = icon ? LMIconImage(icon, (int)(26 * k), on ? 0.1 : 0.9, on ? 0.1 : 0.9, on ? 0.12 : 0.9, 1) : NULL;
                ic.contents = (id)img;
                ic.position = CGPointMake(x + w - 34 * k, y + bh / 2);
                if (img) CGImageRelease(img);
            }
        }
    }
    [CATransaction commit];
    [video overlayChanged];
}

- (void)openPage:(NSString *)kind title:(NSString *)title rows:(NSArray *)rows
{
    int i;
    [pageKind autorelease];
    pageKind = [kind retain];
    [pageLeft autorelease];
    pageLeft = [rows retain];
    [pageRight autorelease];
    pageRight = nil;
    pageCol = 0;
    pageFocusL = 0;
    pageOffL = pageOffR = 0;
    for (i = 0; i < (int)[rows count]; i++)          /* start on the chosen one */
        if ([[[rows objectAtIndex:i] objectForKey:@"checked"] boolValue])
            pageFocusL = i;
    pageTitle.string = title;
    menuOpen = YES;
    osdActive = NO;
    [self orderOverlayIn];
    [self layoutPage];
}

- (void)refreshSettingsRight
{
    NSString *cat = pageFocusL < (int)[pageLeft count] ? [[pageLeft objectAtIndex:pageFocusL] objectForKey:@"data"] : nil;
    [pageRight autorelease];
    pageRight = [[self settingsRightFor:cat] retain];
    pageFocusR = MIN(pageFocusR, MAX(0, (int)[pageRight count] - 1));
}

- (void)openSettings
{
    [self openPage:@"settings" title:@"Settings" rows:[self settingsLeft]];
    pageFocusR = 0;
    [self refreshSettingsRight];
    [self layoutPage];
}

- (void)openMenu                         /* Menu key and the ⋮ button */
{
    [self openSettings];
}

- (void)closePage
{
    menuOpen = NO;
    [self layoutPage];
    lastInput = [NSDate timeIntervalSinceReferenceDate];
    osdActive = YES;                 /* back on the bar, on the button that opened the page */
    [self layoutButtons];
}

/* a new transcode at the same place (quality, tracks, subtitle size changed) */
- (void)restartHere
{
    double at = [self position];
    [NSThread detachNewThreadSelector:@selector(stopTranscode) toTarget:playback withObject:nil];
    [playback autorelease];
    playback = [[LMPlayback alloc] initWithEntry:entry quality:LMQualityFrom(LMChosenQuality())];
    [self open:at];
}

- (void)tracksThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *what = [a objectAtIndex:0];
    id d = [a objectAtIndex:1];
    NSString *part = [[playback streams] objectForKey:@"partId"];
    if ([what isEqual:@"audio"]) {
        LMSelectStreams(entry, part, [d objectForKey:@"id"], nil);
        LMRememberTracks(entry, d, nil);
    } else {
        LMSelectStreams(entry, part, nil, d == [NSNull null] ? @"0" : [d objectForKey:@"id"]);
        LMRememberTracks(entry, nil, d == [NSNull null] ? nil : d);
    }
    [self performSelectorOnMainThread:@selector(restartHere) withObject:nil waitUntilDone:NO];
    [pool release];
}

/* Return on a row: carry it out. Lists close (as Plex's do); Settings stays open. */
- (void)pageChoose
{
    BOOL two = [pageKind isEqual:@"settings"];
    NSArray *items = two ? pageRight : pageLeft;
    int f = two ? pageFocusR : pageFocusL;
    NSDictionary *d = f < (int)[items count] ? [items objectAtIndex:f] : nil;
    NSString *what = [d objectForKey:@"do"];
    id v = [d objectForKey:@"data"];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (!what)
        return;
    if ([what isEqual:@"openLanguage"]) {
        [self openPage:@"single:language" title:@"Language" rows:[self languageRows]];
        return;
    }
    if ([what isEqual:@"size"]) {
        int sizes[] = { 100, 125, 150, 200, 75 }, cur = (int)[ud integerForKey:@"LMSubtitleSize"], i, next = 125;
        for (i = 0; i < 5; i++)
            if (sizes[i] == (cur > 0 ? cur : 100))
                next = sizes[(i + 1) % 5];
        [ud setInteger:next forKey:@"LMSubtitleSize"];
        if (selectedOf([[playback streams] objectForKey:@"subs"]))
            [self restartHere];
    } else if ([what isEqual:@"cycle"]) {
        NSArray *vals = [NSArray arrayWithObjects:@"Manual", @"Automatic", @"Off", nil];
        NSUInteger at = [vals indexOfObject:LMPref(v, @"Manual")];
        [ud setObject:[vals objectAtIndex:at == NSNotFound ? 0 : (at + 1) % 3] forKey:v];
    } else if ([what isEqual:@"autoplay"]) {
        [ud setBool:!autoplayOn() forKey:@"LMAutoplay"];
    } else if ([what isEqual:@"framerate"]) {
        [ud setObject:LMFrameRateCapped() ? @"Original" : @"30" forKey:@"LMFrameRate"];
        [self restartHere];
    } else if ([what isEqual:@"passthrough"]) {
        [ud setObject:LMPassthroughOn() ? @"Off" : @"On" forKey:@"LMPassthrough"];
        [self restartHere];
    } else if ([what isEqual:@"quality"]) {
        LMSetChosenQuality(v == [NSNull null] ? nil : v);
        NSLog(@"Lumina: quality now %@", [LMChosenQuality() objectForKey:@"title"]);
        [self restartHere];
    } else if ([what isEqual:@"chapter"]) {
        seekTarget = [v doubleValue];
        seeking = YES;
        stepIndex = 0;
        lastInput = [NSDate timeIntervalSinceReferenceDate] - SEEK_SETTLE;
        [self closePage];
        return;
    } else if ([what isEqual:@"queueItem"]) {
        if ([queue count]) {                     /* drop what comes before the chosen one */
            while ([queue count] && [queue objectAtIndex:0] != v)
                [queue removeObjectAtIndex:0];
        }
        [nextEntry autorelease];
        nextEntry = [v retain];
        wantNext = YES;
        [self closePage];
        return;
    } else if ([what isEqual:@"audio"] || [what isEqual:@"sub"]) {
        stateL.string = @"Changing tracks…";
        stateL.hidden = NO;
        [NSThread detachNewThreadSelector:@selector(tracksThread:) toTarget:self withObject:[NSArray arrayWithObjects:what, v, nil]];
        if (!two) {
            [self closePage];
            return;
        }
    }
    if (!two) {
        [self closePage];
        return;
    }
    [pageLeft autorelease];                      /* the new values */
    pageLeft = [[self settingsLeft] retain];
    [self refreshSettingsRight];
    [self layoutPage];
}

- (BOOL)pageAction:(LMAction)a
{
    BOOL two = [pageKind isEqual:@"settings"];
    if (!two) {
        if (a == LMActUp && pageFocusL > 0) pageFocusL--;
        else if (a == LMActDown && pageFocusL < (int)[pageLeft count] - 1) pageFocusL++;
        else if (a == LMActSelect) { [self pageChoose]; return YES; }
        else if (a == LMActBack || a == LMActMenu) {
            [self closePage];
            return YES;
        }
        [self layoutPage];
        return YES;
    }
    if (pageCol == 0) {
        if (a == LMActUp && pageFocusL > 0) { pageFocusL--; pageFocusR = 0; pageOffR = 0; [self refreshSettingsRight]; }
        else if (a == LMActDown && pageFocusL < (int)[pageLeft count] - 1) { pageFocusL++; pageFocusR = 0; pageOffR = 0; [self refreshSettingsRight]; }
        else if ((a == LMActRight || a == LMActSelect) && [pageRight count]) {
            int i;
            pageCol = 1;
            for (i = 0; i < (int)[pageRight count]; i++)
                if ([[[pageRight objectAtIndex:i] objectForKey:@"checked"] boolValue])
                    pageFocusR = i;
        }
        else if (a == LMActBack || a == LMActMenu || a == LMActLeft) { [self closePage]; return YES; }
    } else {
        if (a == LMActUp && pageFocusR > 0) pageFocusR--;
        else if (a == LMActDown && pageFocusR < (int)[pageRight count] - 1) pageFocusR++;
        else if (a == LMActSelect) { [self pageChoose]; return YES; }
        else if (a == LMActLeft || a == LMActBack) pageCol = 0;
    }
    [self layoutPage];
    return YES;
}

/* ---- stepped skips (PlexKodiConnect's): each press within STEP_WINDOW of the last
   makes the step bigger: 10 s, 30 s, 1, 3, 5, 10 min. While a skip is still pending, the
   other direction steps back down (Kodi's way); after it has happened, the same
   direction keeps growing from where you are and the other starts again small. ---- */

static const double kSteps[] = { 10, 30, 60, 180, 300, 600 };

- (void)stepSeek:(int)dir
{
    if (live)
        return;                     /* live: no seeking */
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    double dur = [playback duration], step;
    BOOL recent = now - lastStepTime < STEP_WINDOW && stepIndex != 0;
    BOOL maxed = abs(stepIndex) >= 6 && (stepIndex > 0) == (dir > 0) && now - lastStepTime < STEP_HOLD;
    if (recent && seeking) {
        int n = stepIndex + dir;
        if (n == 0) n = dir;                         /* no zero step: cross to the other side */
        if (abs(stepIndex) >= 6 && (stepIndex > 0) == (dir > 0))
            stepBase += kSteps[5] * dir;             /* past 10 min: another 10 min each press (user 2026-12-28) */
        stepIndex = MAX(-6, MIN(6, n));
    } else if (maxed) {                              /* the 10 min step is reached: it stays (the seek's */
        stepBase = seeking ? seekTarget : [self position];   /* restart took longer than STEP_WINDOW) */
    } else if (recent && (stepIndex > 0) == (dir > 0)) {
        stepIndex = MAX(-6, MIN(6, stepIndex + dir));
        stepBase = [self position];
    } else {
        stepIndex = dir;
        stepBase = seeking ? seekTarget : [self position];
    }
    step = kSteps[abs(stepIndex) - 1] * (stepIndex > 0 ? 1 : -1);
    seekTarget = MAX(0, MIN(dur > 0 ? dur - 5 : 1e9, stepBase + step));
    seeking = YES;
    lastInput = now;
    lastStepTime = now;
    [self updateScrubber];
}

/* ⏮: the start of this chapter (or the one before, near its start); no chapters: the start.
   ⏭: the next chapter; past the last, the next episode or queued item. */
- (void)prevNext:(int)dir
{
    if (live)
        return;
    NSArray *ch = [[playback streams] objectForKey:@"chapters"];
    double pos = seeking ? seekTarget : [self position], to = -1;
    int i;
    if (dir < 0) {
        to = 0;
        for (i = 0; i < (int)[ch count]; i++) {
            double s = [[[ch objectAtIndex:i] objectForKey:@"start"] doubleValue];
            if (s <= pos - 5) to = s;
        }
    } else {
        for (i = 0; i < (int)[ch count] && to < 0; i++) {
            double s = [[[ch objectAtIndex:i] objectForKey:@"start"] doubleValue];
            if (s > pos + 1) to = s;
        }
        if (to < 0) {
            if (nextEntry) wantNext = YES;
            return;
        }
    }
    seekTarget = to;
    seeking = YES;
    stepIndex = 0;
    lastInput = [NSDate timeIntervalSinceReferenceDate] - SEEK_SETTLE + 0.3;
    [self updateScrubber];
}

/* ---- input ---- */

- (BOOL)performAction:(LMAction)a
{
    lm_engine *e = engine;
    if (menuOpen)
        return [self pageAction:a];
    if (upShown && !osdActive) {
        if (a == LMActSelect) { wantNext = YES; return YES; }
        if (a == LMActBack) {
            [self hideUpNext];
            upDismissed = YES;           /* keep watching the credits */
            if (finishedWait)
                [self stop];
            return YES;
        }
    }
    if ((a == LMActNext) && [self isTrailer]) {
        wantNext = YES;                   /* skip this trailer */
        return YES;
    }
    if (!skipBg.hidden && !osdActive && a == LMActSelect) {
        [self skipNow];
        return YES;
    }
    [self showOverlay];
    if (osdActive && skipFocus) {        /* the Skip button, reached with Up from the bar */
        if (skipBg.hidden || a == LMActDown || a == LMActBack)
            skipFocus = NO;
        else if (a == LMActSelect) {
            skipFocus = NO;
            [self skipNow];
        }
        [self layoutButtons];
        return YES;
    }
    if (osdActive && a == LMActUp && !skipBg.hidden) {
        skipFocus = YES;
        [self layoutButtons];
        return YES;
    }
    if (osdActive) {            /* the bar's buttons have the keyboard */
        NSString *what;
        if (a == LMActLeft && osdFocus > 0) {
            osdFocus--;
            while (live && osdFocus >= 2 && osdFocus <= 6 && osdFocus != 4) osdFocus--;     /* live: past the dimmed ones */
        } else if (a == LMActRight && osdFocus < (int)[buttons count] - 1) {
            osdFocus++;
            while (live && osdFocus >= 2 && osdFocus <= 6 && osdFocus != 4) osdFocus++;
        }
        else if (a == LMActBack || a == LMActUp) { osdActive = NO; lastInput -= OVERLAY_IDLE - 0.5; }
        else if (a == LMActDown) { osdActive = NO; }
        else if (a == LMActSelect) {
            what = [[buttons objectAtIndex:osdFocus] objectAtIndex:2];
            if ([what isEqual:@"rew"] || [what isEqual:@"ff"])
                [self stepSeek:[what isEqual:@"ff"] ? 1 : -1];
            else if ([what isEqual:@"prev"] || [what isEqual:@"next"])
                [self prevNext:[what isEqual:@"next"] ? 1 : -1];
            else if ([what isEqual:@"stop"]) {
                [self stop];
                return YES;
            } else if ([what isEqual:@"play"]) {
                osdActive = NO;
                [self performAction:LMActPlayPause];
                osdActive = YES;
            } else if ([what isEqual:@"cc"]) {
                [self openPage:@"single:language" title:@"Subtitles" rows:[self languageRows]];
                return YES;
            } else if ([what isEqual:@"quality"]) {
                [self openPage:@"single:quality" title:@"Quality" rows:[self qualityRows]];
                return YES;
            } else if ([what isEqual:@"queue"]) {
                [self openPage:@"single:queue" title:@"Up Next" rows:[self queueRows]];
                return YES;
            } else if ([what isEqual:@"vdots"]) {
                [self openSettings];
                return YES;
            }
        } else if (a == LMActPlayPause) {
            osdActive = NO;
            [self performAction:LMActPlayPause];
            osdActive = YES;
        }
        [self layoutButtons];
        return YES;
    }
    switch (a) {
    case LMActSelect:              /* Return with the bar hidden: show it, on play/pause */
    case LMActUp:
    case LMActDown:
        osdActive = YES;
        osdFocus = 4;
        [self layoutButtons];
        return YES;
    case LMActPlayPause:
        if (e && !opening) {
            lm_engine_pause(e, !lm_engine_paused(e));
            {
                char st[256];
                lm_engine_stats(e, st, sizeof st);
                NSLog(@"Lumina: %@ at %@: %s", lm_engine_paused(e) ? @"paused" : @"resumed", timeString([self position]), st);
            }
            [together notePlayPause];          /* the room follows */
            [self layoutButtons];
            [NSThread detachNewThreadSelector:@selector(reportThread:) toTarget:self withObject:
             [NSArray arrayWithObjects:lm_engine_paused(e) ? @"paused" : @"playing", [NSNumber numberWithDouble:[self position]],
              [NSNumber numberWithBool:YES], nil]];
        }
        return YES;
    case LMActLeft:
    case LMActRight:
        [self stepSeek:a == LMActRight ? 1 : -1];
        return YES;
    case LMActPrevious:
    case LMActNext:
        [self prevNext:a == LMActNext ? 1 : -1];
        return YES;
    case LMActMenu:
        [self openSettings];
        return YES;
    case LMActBack:                /* not a stop (user, 2026-12-15): the bar, on its Stop button */
        osdActive = YES;
        osdFocus = 7;
        [self layoutButtons];
        return YES;
    default:
        return NO;
    }
}

- (void)mouseMovedIn:(NSEvent *)ev
{
    CGPoint p;
    if (!LMMouseEnabled())
        return;
    [self showOverlay];
    if (!desk)
        return;
    p = NSPointToCGPoint([video convertPoint:[ev locationInWindow] fromView:nil]);
    if (menuOpen) {
        [self pageHoverAt:p];
        return;
    }
    {
        int h = [self deskButtonAt:p];
        if (h != deskHover) {
            deskHover = h;
            [self layoutButtons];
        }
        deskHoverX = CGRectContainsPoint(CGRectInset(track.frame, 0, -14), p) && !live ? p.x : -1;
        [video overlayChanged];
    }
}

- (void)mouseDownIn:(NSEvent *)ev
{
    NSPoint p;
    CGRect hit;
    CGPoint cp;
    if (!LMMouseEnabled())
        return;
    p = [video convertPoint:[ev locationInWindow] fromView:nil];
    cp = NSPointToCGPoint(p);
    if (menuOpen && desk) {
        [self pageClickAt:cp];
        [video overlayChanged];
        return;
    }
    [self showOverlay];
    if (!skipBg.hidden && CGRectContainsPoint(skipBg.frame, cp)) {         /* Skip Intro / Credits */
        [self skipNow];
        return;
    }
    if (upShown && CGRectContainsPoint(upPanel.frame, cp)) {                /* Up Next: play it now */
        wantNext = YES;
        return;
    }
    if (desk) {
        int b = [self deskButtonAt:cp];
        if (b >= 0) {
            [self clickButton:b];
            [video overlayChanged];
            return;
        }
        if (deskBack && CGRectContainsPoint(CGRectInset(deskBack.frame, -4, -4), cp)) {
            [self stop];                                                  /* the round "<": back to the page */
            return;
        }
    }
    hit = CGRectInset(track.frame, 0, desk ? -14 : -20 * k);
    if (CGRectContainsPoint(hit, cp) && [playback duration] > 0 && !live) {
        seekTarget = MAX(0, MIN([playback duration] - 1, (p.x - track.frame.origin.x) / track.frame.size.width * [playback duration]));
        seeking = YES;
        scrubbing = desk;                                                 /* dragging moves it; letting go goes there */
        lastInput = [NSDate timeIntervalSinceReferenceDate] - (desk ? 0 : SEEK_SETTLE);
        [self updateScrubber];
        return;
    }
    if (!desk && p.x < 120 * k && p.y > root.bounds.size.height - 120 * k) {
        [self stop];                         /* the top left corner: back */
        return;
    }
    if (desk && overlayShown && CGRectContainsPoint(shade.frame, cp))
        return;                              /* the bar's own empty parts do nothing */
    [self performAction:LMActPlayPause];
}

/* tests: the overlay's layers drawn into a PNG over black (the quad can't capture its GL window) */
- (void)testShot:(NSString *)path
{
    int W = (int)root.bounds.size.width, H = (int)root.bounds.size.height;
    unsigned char *px = calloc(1, (size_t)W * H * 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(px, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGImageRef img;
    NSBitmapImageRep *rep;
    CGContextSetRGBFillColor(cg, 0.08, 0.1, 0.12, 1);
    CGContextFillRect(cg, CGRectMake(0, 0, W, H));
    [root renderInContext:cg];
    img = CGBitmapContextCreateImage(cg);
    rep = [[[NSBitmapImageRep alloc] initWithCGImage:img] autorelease];
    [[rep representationUsingType:NSPNGFileType properties:nil] writeToFile:path atomically:YES];
    CGImageRelease(img);
    CGContextRelease(cg);
    CGColorSpaceRelease(cs);
    free(px);
}

/* tests: a mouse move or click at a point of the player's window (y from the top) */
- (void)testMouse:(NSString *)kind x:(double)x y:(double)yTop
{
    NSPoint p = NSMakePoint(x, root.bounds.size.height - yTop);
    NSEvent *e = [NSEvent mouseEventWithType:[kind isEqual:@"move"] ? NSMouseMoved : NSLeftMouseDown location:p modifierFlags:0 timestamp:0
                                windowNumber:[videoWin windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1];
    if ([kind isEqual:@"move"])
        [self mouseMovedIn:e];
    else {
        [self mouseDownIn:e];
        [self mouseUpIn:e];
    }
    [video overlayChanged];
}

- (void)mouseDraggedIn:(NSEvent *)ev
{
    NSPoint p;
    if (!scrubbing || [playback duration] <= 0)
        return;
    p = [video convertPoint:[ev locationInWindow] fromView:nil];
    seekTarget = MAX(0, MIN([playback duration] - 1, (p.x - track.frame.origin.x) / track.frame.size.width * [playback duration]));
    seeking = YES;
    lastInput = [NSDate timeIntervalSinceReferenceDate];                  /* not yet: still dragging */
    [self updateScrubber];
    [video overlayChanged];
}

- (void)mouseUpIn:(NSEvent *)ev
{
    if (scrubbing) {
        scrubbing = NO;
        lastInput = [NSDate timeIntervalSinceReferenceDate] - SEEK_SETTLE;   /* go there now */
    }
}

- (void)stopThread:(NSArray *)a
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    LMPlayback *p = [a objectAtIndex:0];
    if (live) {
        [pool release];
        return;
    }
    @synchronized(p) {
        [p report:@"stopped" time:[[a objectAtIndex:1] doubleValue] force:YES];
    }
    [p stopTranscode];
    [pool release];
}

- (void)stop
{
    double pos;
    if (closed)
        return;
    closed = YES;
    pos = [self position];
    [together stop];
    if (engine) {
        char st[256];
        lm_engine_stats(engine, st, sizeof st);
        NSLog(@"Lumina: at stop: %s; display %ld ticks, %ld draws", st, video->ticks, video->draws);
    }
    [uiTimer invalidate];
    [video stop];
    [self closeEngine];
    [NSThread detachNewThreadSelector:@selector(stopThread:) toTarget:self
                           withObject:[NSArray arrayWithObjects:playback, [NSNumber numberWithDouble:pos], nil]];
    [self overlayOff];
    [videoWin orderOut:nil];
    if (savedMode) {                       /* the display's own refresh rate again */
        CGDisplaySwitchToMode(CGMainDisplayID(), savedMode);
        CFRelease(savedMode);
        savedMode = NULL;
    }
    NSLog(@"Lumina: stopped %@ at %@", [entry title], timeString(pos));
    [together autorelease];
    together = nil;
    [togetherNote release];
    togetherNote = nil;
    if (playNextEntry && [delegate respondsToSelector:@selector(playerNext:queue:)])
        [delegate playerNext:playNextEntry queue:queue];
    else if ([delegate respondsToSelector:@selector(playerDone:)])
        [delegate playerDone:entry];
}

/* ---- Watch Together ---- */

- (void)setTogether:(LMTogether *)t
{
    [self setTogether:t host:YES roomPaused:NO];
}

- (void)setTogether:(LMTogether *)t host:(BOOL)host roomPaused:(BOOL)p
{
    togetherHost = host;
    togetherLive = NO;
    if (!host) {
        remotePaused = p;
        remotePausedKnown = YES;
    }
    if (t == together)
        return;
    [together stop];
    [together release];
    together = [t retain];
    [together setDelegate:self];
    [together start];
}

- (LMTogether *)together
{
    return together;
}

- (void)showNoticeTitle:(NSString *)t text:(NSString *)s
{
    NSString *line = [s length] ? [NSString stringWithFormat:@"%@: %@", t, s] : t;
    if ([line length] > 70)
        line = [[line substringToIndex:67] stringByAppendingString:@"\u2026"];
    [self showTogetherNote:line];
}

- (void)showTogetherNote:(NSString *)n
{
    [togetherNote release];
    togetherNote = [n copy];
    togetherNoteUntil = [NSDate timeIntervalSinceReferenceDate] + 4;
}

/* someone else paused, played or moved (or the room's state as we join) */
- (void)together:(LMTogether *)t state:(NSDictionary *)s
{
    lm_engine *e = engine;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    BOOL p = [[s objectForKey:@"paused"] boolValue], jump = [[s objectForKey:@"seek"] boolValue];
    double to = [[s objectForKey:@"position"] doubleValue], mine = seeking ? seekTarget : [self position];
    NSString *by = [s objectForKey:@"by"];
    if (closed || t != together || live || (togetherHost && !togetherLive))
        return;                                    /* a host leads until its video is up */
    remotePaused = p;
    remotePausedKnown = YES;
    /* a seek of theirs: go there. Drifting apart (a slow start, a hiccup): catch up, but not
       too eagerly: each of our seeks restarts the server's transcode (a few seconds) */
    if ((jump && fabs(to - mine) > 1.5) ||
        (!jump && !seeking && !opening && e && fabs(to - mine) > (p ? 3 : 10) && now - lastSyncSeek > 20)) {
        NSLog(@"Lumina: Watch Together: %@ to %@ (we're at %@)", jump ? @"follow a seek" : @"catch up", timeString(to), timeString(mine));
        seekTarget = MAX(0, to + (p ? 0 : 3));     /* a moving target: aim a little ahead */
        seeking = YES;
        remoteSeek = YES;
        lastInput = now - SEEK_SETTLE;             /* at once */
        if (jump && by)
            [self showTogetherNote:[NSString stringWithFormat:@"%@ moved to %@", by, timeString(to)]];
        [self showOverlay];
        [self updateScrubber];
    }
    if (e && !opening && (lm_engine_paused(e) != 0) != p) {
        lm_engine_pause(e, p);
        NSLog(@"Lumina: Watch Together: %@ %@", by ? by : @"the room", p ? @"paused" : @"played");
        [self showTogetherNote:[NSString stringWithFormat:@"%@ %@", by ? by : @"Watch Together:", p ? @"paused" : @"played"]];
        [self layoutButtons];
        [self showOverlay];
        [NSThread detachNewThreadSelector:@selector(reportThread:) toTarget:self withObject:
         [NSArray arrayWithObjects:p ? @"paused" : @"playing", [NSNumber numberWithDouble:[self position]], [NSNumber numberWithBool:YES], nil]];
    }
}

- (void)together:(LMTogether *)t note:(NSString *)what
{
    if (t == together && !closed) {
        NSLog(@"Lumina: Watch Together: %@", what);
        [self showTogetherNote:what];
    }
}

- (void)togetherClosed:(LMTogether *)t why:(NSString *)why
{
    if (t != together || closed)
        return;
    [self showTogetherNote:[NSString stringWithFormat:@"%@: playing on your own", why]];
    [together autorelease];
    together = nil;                                /* the video goes on, just not in step */
}
@end
