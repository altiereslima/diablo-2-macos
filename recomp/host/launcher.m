// Janela inicial do Diablo II: Lord of Destruction para macOS Nativo.
// Identidade visual alinhada ao launcher portátil (capa com Baal + arco gótico, fonte Cinzel,
// paleta obsidiana/pergaminho/ouro, 5 abas: Jogar, Idioma, Vídeo, Controle, Multijogador).
// Preferências salvas em <data>/launcher.plist e exportadas como variáveis de ambiente para o runtime.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <Metal/Metal.h>
#import <ImageIO/ImageIO.h>
#import <GameController/GameController.h>
#import <QuartzCore/QuartzCore.h>
#include <CommonCrypto/CommonDigest.h>
#include <mach-o/dyld.h>
#include <zlib.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include "crash_log.h"

// ---------------------------------------------------------------- configurações & paleta
@interface DSRow : NSObject
@property NSString *title;
@property NSArray<NSDictionary *> *choices;
@property NSInteger index;
@property (copy) void (^activate)(void);
@property (copy) BOOL (^shown)(void);
@end
@implementation DSRow @end

static NSColor *rgb(double r, double g, double b, double a) { return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a]; }
static NSColor *c_cover(void)        { return rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 1); }   /* #110D0C */
static NSColor *c_base(void)         { return rgb(24 / 255.0, 18 / 255.0, 17 / 255.0, 1); }   /* #181211 */
static NSColor *c_panel(void)        { return rgb(37 / 255.0, 27 / 255.0, 25 / 255.0, 1); }   /* #251B19 */
static NSColor *c_panel_hi(void)     { return rgb(49 / 255.0, 36 / 255.0, 32 / 255.0, 1); }   /* #312420 */
static NSColor *c_line(double a)     { return rgb(135 / 255.0, 100 / 255.0, 80 / 255.0, a); } /* #876450 */
static NSColor *c_ink(void)          { return rgb(251 / 255.0, 235 / 255.0, 219 / 255.0, 1); }/* #FBEBDB */
static NSColor *c_muted(void)        { return rgb(201 / 255.0, 173 / 255.0, 150 / 255.0, 1); }/* #C9AD96 */
static NSColor *c_accent(void)       { return rgb(239 / 255.0, 171 / 255.0, 107 / 255.0, 1); }/* #EFAB6B */
static NSColor *c_accent_hi(void)    { return rgb(252 / 255.0, 194 / 255.0, 139 / 255.0, 1); }/* #FCC28B */
static NSColor *c_error(void)        { return rgb(255 / 255.0, 154 / 255.0, 140 / 255.0, 1); }/* #FF9A8C */
static NSColor *c_ember(double a)    { return rgb(0.96, 0.44, 0.12, a); }
static NSColor *c_blood(double a)    { return rgb(0.36, 0.05, 0.03, a); }

static BOOL cinzel_registered;
static void register_cinzel_from(NSArray<NSString *> *dirs)
{
    if (cinzel_registered) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *d in dirs) {
        NSString *p = [d stringByAppendingPathComponent:@"Cinzel.ttf"];
        if ([fm fileExistsAtPath:p]) {
            CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:p], kCTFontManagerScopeProcess, NULL);
            cinzel_registered = YES;
            return;
        }
    }
}

static NSFont *cinzel(CGFloat size, BOOL bold)
{
    NSFont *f = [NSFont fontWithName:bold ? @"Cinzel-Bold" : @"Cinzel-Regular" size:size];
    if (!f) f = [NSFont fontWithName:@"Cinzel" size:size];
    if (!f) f = [NSFont fontWithName:bold ? @"Copperplate-Bold" : @"Copperplate" size:size];
    return f ?: [NSFont systemFontOfSize:size weight:bold ? NSFontWeightBold : NSFontWeightSemibold];
}

static NSFont *ui_font(CGFloat size, NSFontWeight w)
{
    return [NSFont systemFontOfSize:size weight:w];
}

static double hash01(double x) { double s = sin(x * 12.9898) * 43758.5453; return s - floor(s); }

// ---------------------------------------------------------------- imagens & cache
static NSImage *offscreen(NSSize size, CGFloat scale, void (^draw)(void))
{
    NSInteger pw = MAX(1, (NSInteger)ceil(size.width * scale));
    NSInteger ph = MAX(1, (NSInteger)ceil(size.height * scale));
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:pw pixelsHigh:ph
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep;
    rep.size = size;
    CGContextRef cg = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep].CGContext;
    [NSGraphicsContext saveGraphicsState];
    CGContextTranslateCTM(cg, 0, size.height);
    CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    NSImage *img = [[NSImage alloc] initWithSize:size];
    [img addRepresentation:rep];
    return img;
}

static void draw_fill(NSImage *img, NSRect r, CGFloat alpha, CGFloat fx, CGFloat fy)
{
    if (!img) return;
    NSSize s = img.size;
    if (s.width <= 0 || s.height <= 0) return;
    CGFloat k = MAX(r.size.width / s.width, r.size.height / s.height);
    CGFloat w = r.size.width / k, h = r.size.height / k;
    CGFloat x = (s.width - w) * fx, y = (s.height - h) * (1.0 - fy);
    [img drawInRect:r fromRect:NSMakeRect(x, y, w, h) operation:NSCompositingOperationSourceOver
           fraction:alpha respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
}

/* Recorta o retrato do Baal (0.151..0.849 x, 0.055..0.645 y) e aplica bordas esfumaçadas como no launcher Windows. */
static NSImage *make_feathered_baal(NSImage *src, NSInteger outW, NSInteger outH)
{
    if (!src || src.size.width < 32 || src.size.height < 32) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:outW pixelsHigh:outH
                                                                 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:outW * 4 bitsPerPixel:32];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep;
    rep.size = NSMakeSize(outW, outH);
    CGContextRef cg = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep].CGContext;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO]];
    NSSize s = src.size;
    /* NSImage fromRect usa origem no canto inferior esquerdo; topo 0.055..0.645 -> y_bottom = 1 - 0.645 = 0.355 */
    NSRect crop = NSMakeRect(s.width * 0.151, s.height * (1.0 - 0.645), s.width * 0.698, s.height * 0.590);
    [src drawInRect:NSMakeRect(0, 0, outW, outH) fromRect:crop operation:NSCompositingOperationCopy fraction:1.0
     respectFlipped:NO hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
    [NSGraphicsContext restoreGraphicsState];

    uint8_t *px = rep.bitmapData;
    NSInteger stride = rep.bytesPerRow;
    for (NSInteger y = 0; y < outH; y++) {
        double v = (double)y / (double)MAX(1, outH - 1);   /* 0 = topo, 1 = base */
        double ay = 1.0;
        if (v < 0.14) ay = v / 0.14;
        else if (v > 0.68) ay = MAX(0.0, (1.0 - v) / 0.32);
        ay = ay * ay * (3.0 - 2.0 * ay);
        uint8_t *row = px + y * stride;
        for (NSInteger x = 0; x < outW; x++) {
            double u = (double)x / (double)MAX(1, outW - 1);
            double ax = 1.0;
            if (u < 0.20) ax = u / 0.20;
            else if (u > 0.80) ax = (1.0 - u) / 0.20;
            ax = ax * ax * (3.0 - 2.0 * ax);
            double dx = (u - 0.5) / 0.52, dy = (v - 0.44) / 0.56;
            double rad = sqrt(dx * dx + dy * dy);
            double ar = rad < 0.72 ? 1.0 : MAX(0.0, 1.0 - (rad - 0.72) / 0.42);
            ar = ar * ar * (3.0 - 2.0 * ar);
            double a = ay * ax * ar;
            row[x * 4 + 0] = (uint8_t)lround(row[x * 4 + 0] * a);
            row[x * 4 + 1] = (uint8_t)lround(row[x * 4 + 1] * a);
            row[x * 4 + 2] = (uint8_t)lround(row[x * 4 + 2] * a);
            row[x * 4 + 3] = (uint8_t)lround(row[x * 4 + 3] * a);
        }
    }
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(outW, outH)];
    [img addRepresentation:rep];
    return img;
}

static NSString *connected_controller_name(void)
{
    GCController *c = nil;
    if (@available(macOS 11.3, *)) c = GCController.current;
    if (!c) c = GCController.controllers.firstObject;
    if (!c) return nil;
    return c.vendorName.length ? c.vendorName : @"Controle conectado";
}

// ---------------------------------------------------------------- view principal (1060 x 670)
enum {
    TAB_PLAY = 0,
    TAB_LANG = 1,
    TAB_VIDEO = 2,
    TAB_CTRL = 3,
    TAB_MP = 4,
    TAB_COUNT = 5,
};

enum {
    HIT_NONE = -1,
    HIT_PLAY = 100,
    HIT_QUIT = 101,
    HIT_SAVES = 102,
    HIT_FILES = 103,
    HIT_UPDATE = 104,
    HIT_TAB = 200,      /* 200..204 */
    HIT_LANG = 300,     /* 300..301 */
    HIT_ROW = 1000,     /* 1000 + 10*k + {0=esq, 1=valor, 2=dir} */
};

enum { NAV_LEFT = 1, NAV_RIGHT, NAV_UP, NAV_DOWN, NAV_OK, NAV_BACK, NAV_PLAY, NAV_PREV_TAB, NAV_NEXT_TAB };

@interface DSLaunchView : NSView
@property NSInteger tab;
@property NSInteger focus;
@property NSInteger hover;
@property NSInteger pressed;
@property BOOL keyed;
@property NSImage *coverBg;
@property NSImage *baalImg;
@property NSString *note;
@property double t;
@property NSMutableDictionary *cache;
@property DSRow *langRow;
@property DSRow *ctrlRow;
@property DSRow *crashRow;
@property DSRow *updRow;
@property NSArray<DSRow *> *videoRows;
@property NSArray<DSRow *> *mpRows;
@property (copy) NSString *(^videoSummary)(void);
@property (copy) NSString *(^mpSummary)(void);
@property (copy) NSString *(^groundSummary)(void);
@property (copy) void (^onPlay)(void);
@property (copy) void (^onQuit)(void);
@property (copy) void (^onChange)(void);
@property (copy) void (^onSaves)(void);
@property (copy) void (^onFiles)(void);
@property (copy) void (^onUpdate)(void);
@end

@implementation DSLaunchView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (CGFloat)scale { return self.window ? self.window.backingScaleFactor : 2.0; }

- (NSArray<DSRow *> *)activeRows
{
    if (self.tab == TAB_PLAY) return self.crashRow ? @[self.crashRow] : @[];
    if (self.tab == TAB_CTRL) return self.ctrlRow ? @[self.ctrlRow] : @[];
    NSArray<DSRow *> *src = self.tab == TAB_VIDEO ? self.videoRows : self.tab == TAB_MP ? self.mpRows : nil;
    if (!src) return @[];
    NSMutableArray<DSRow *> *a = [NSMutableArray array];
    for (DSRow *r in src) if (!r.shown || r.shown()) [a addObject:r];
    return a;
}

- (NSInteger)focusCount
{
    switch (self.tab) {
    case TAB_PLAY:  return 4;   /* 0=Saves, 1=Pasta, 2=Atualizações, 3=Registro de Erros */
    case TAB_LANG:  return 2;   /* 0=PT-BR, 1=EN */
    case TAB_VIDEO: return MAX(1, (NSInteger)self.activeRows.count);
    case TAB_CTRL:  return 1;   /* 0=Usar controle */
    case TAB_MP:    return MAX(1, (NSInteger)self.activeRows.count);
    default:        return 1;
    }
}

- (void)clampFocus
{
    NSInteger n = self.focusCount;
    if (self.focus >= n) self.focus = MAX(0, n - 1);
    if (self.focus < 0) self.focus = 0;
}

/* ---- geometria (1060 x 670) ---- */
- (CGFloat)coverW { return 384.0; }
- (CGFloat)contentX { return 412.0; }
- (CGFloat)contentW { return 620.0; }
- (CGFloat)footerY { return 597.0; }

- (NSRect)tabRect:(NSInteger)i
{
    CGFloat w = self.contentW / TAB_COUNT;
    return NSMakeRect(self.contentX + i * w, 20, w, 40);
}
- (NSRect)playRect { return NSMakeRect(self.bounds.size.width - 28 - 134, self.footerY + 14, 134, 44); }
- (NSRect)quitRect { return NSMakeRect(self.bounds.size.width - 28 - 134 - 12 - 96, self.footerY + 16, 96, 40); }
- (NSRect)actionRect:(NSInteger)k
{
    CGFloat gap = 12, w = (self.contentW - 2 * gap) / 3.0;
    return NSMakeRect(self.contentX + k * (w + gap), 392, w, 46);
}
- (NSRect)langCardRect:(NSInteger)k
{
    return NSMakeRect(self.contentX, 150 + k * 130, self.contentW, 116);
}
- (NSRect)rowRect:(NSInteger)k
{
    if (self.tab == TAB_PLAY) return NSMakeRect(self.contentX, 456, self.contentW, 56);
    if (self.tab == TAB_CTRL) return NSMakeRect(self.contentX, 126, self.contentW, 52);
    NSInteger n = MAX(1, (NSInteger)self.activeRows.count);
    CGFloat topY = self.tab == TAB_VIDEO ? 122.0 : 138.0;
    CGFloat avail = self.footerY - 14.0 - topY;
    CGFloat step = MIN(52.0, floor(avail / (CGFloat)n));
    return NSMakeRect(self.contentX, topY + k * step, self.contentW, MAX(34.0, step - 4.0));
}
- (NSRect)rowLeftArrow:(NSInteger)k  { NSRect r = [self rowRect:k]; return NSMakeRect(NSMaxX(r) - 246, NSMidY(r) - 15, 28, 30); }
- (NSRect)rowValueRect:(NSInteger)k  { NSRect r = [self rowRect:k]; return NSMakeRect(NSMaxX(r) - 216, NSMidY(r) - 15, 186, 30); }
- (NSRect)rowRightArrow:(NSInteger)k { NSRect r = [self rowRect:k]; return NSMakeRect(NSMaxX(r) - 28,  NSMidY(r) - 15, 28, 30); }

- (NSInteger)hit:(NSPoint)p
{
    if (NSPointInRect(p, self.playRect)) return HIT_PLAY;
    if (NSPointInRect(p, self.quitRect)) return HIT_QUIT;
    for (NSInteger i = 0; i < TAB_COUNT; i++) if (NSPointInRect(p, [self tabRect:i])) return HIT_TAB + i;
    if (self.tab == TAB_PLAY) {
        if (NSPointInRect(p, [self actionRect:0])) return HIT_SAVES;
        if (NSPointInRect(p, [self actionRect:1])) return HIT_FILES;
        if (NSPointInRect(p, [self actionRect:2])) return HIT_UPDATE;
    } else if (self.tab == TAB_LANG) {
        for (NSInteger k = 0; k < 2; k++) if (NSPointInRect(p, [self langCardRect:k])) return HIT_LANG + k;
    }
    NSArray<DSRow *> *rows = self.activeRows;
    for (NSInteger k = 0; k < (NSInteger)rows.count; k++) {
        if (NSPointInRect(p, [self rowLeftArrow:k]))  return HIT_ROW + 10 * k + 0;
        if (NSPointInRect(p, [self rowRightArrow:k])) return HIT_ROW + 10 * k + 2;
        if (NSPointInRect(p, [self rowValueRect:k]))  return HIT_ROW + 10 * k + 1;
        if (NSPointInRect(p, [self rowRect:k]))       return HIT_ROW + 10 * k + 1;
    }
    return HIT_NONE;
}

- (void)updateTrackingAreas
{
    for (NSTrackingArea *t in self.trackingAreas) [self removeTrackingArea:t];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds
                                                       options:NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                         owner:self userInfo:nil]];
}

- (void)mouseMoved:(NSEvent *)e
{
    NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]];
    if (h != self.hover) { self.hover = h; self.needsDisplay = YES; }
}
- (void)mouseDown:(NSEvent *)e
{
    self.pressed = [self hit:[self convertPoint:e.locationInWindow fromView:nil]];
    self.keyed = NO;
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)e
{
    NSInteger h = [self hit:[self convertPoint:e.locationInWindow fromView:nil]], p = self.pressed;
    self.pressed = HIT_NONE;
    self.needsDisplay = YES;
    if (h != p || h == HIT_NONE) return;
    [self press:h];
}

- (void)stepRow:(NSInteger)k by:(NSInteger)dir
{
    NSArray<DSRow *> *rows = self.activeRows;
    if (k < 0 || k >= (NSInteger)rows.count) return;
    DSRow *r = rows[(NSUInteger)k];
    if (r.activate) { r.activate(); [self clampFocus]; self.needsDisplay = YES; return; }
    NSInteger n = (NSInteger)r.choices.count;
    if (n <= 1) return;
    r.index = (r.index + dir + n) % n;
    self.needsDisplay = YES;
    if (self.onChange) self.onChange();
    [self clampFocus];
}

- (void)press:(NSInteger)h
{
    if (h == HIT_PLAY)   { if (self.onPlay)   self.onPlay();   return; }
    if (h == HIT_QUIT)   { if (self.onQuit)   self.onQuit();   return; }
    if (h == HIT_SAVES)  { if (self.onSaves)  self.onSaves();  return; }
    if (h == HIT_FILES)  { if (self.onFiles)  self.onFiles();  return; }
    if (h == HIT_UPDATE) { if (self.onUpdate) self.onUpdate(); return; }
    if (h >= HIT_TAB && h < HIT_TAB + TAB_COUNT) {
        self.tab = h - HIT_TAB; self.focus = 0; self.hover = HIT_NONE;
        [self clampFocus]; self.needsDisplay = YES; return;
    }
    if (h >= HIT_LANG && h < HIT_LANG + 2) {
        self.langRow.index = h - HIT_LANG; self.focus = h - HIT_LANG;
        if (self.onChange) self.onChange();
        self.needsDisplay = YES; return;
    }
    if (h >= HIT_ROW) {
        NSInteger rel = h - HIT_ROW, k = rel / 10, part = rel % 10;
        self.focus = self.tab == TAB_PLAY ? 3 : k;
        [self stepRow:k by:part == 0 ? -1 : 1];
    }
}

- (void)nav:(int)n
{
    self.keyed = YES;
    self.needsDisplay = YES;
    if (n == NAV_PLAY) { if (self.onPlay) self.onPlay(); return; }
    if (n == NAV_BACK) { if (self.onQuit) self.onQuit(); return; }
    if (n == NAV_PREV_TAB) { self.tab = (self.tab + TAB_COUNT - 1) % TAB_COUNT; self.focus = 0; [self clampFocus]; return; }
    if (n == NAV_NEXT_TAB) { self.tab = (self.tab + 1) % TAB_COUNT; self.focus = 0; [self clampFocus]; return; }

    NSInteger fc = self.focusCount;
    if (self.tab == TAB_PLAY) {
        if (n == NAV_UP)    { self.focus = self.focus == 3 ? 0 : 3; return; }
        if (n == NAV_DOWN)  { self.focus = self.focus < 3 ? 3 : 0; return; }
        if (n == NAV_LEFT)  { if (self.focus < 3) self.focus = (self.focus + 2) % 3; else [self stepRow:0 by:-1]; return; }
        if (n == NAV_RIGHT) { if (self.focus < 3) self.focus = (self.focus + 1) % 3; else [self stepRow:0 by:1]; return; }
        if (n == NAV_OK) {
            if (self.focus == 0) [self press:HIT_SAVES];
            else if (self.focus == 1) [self press:HIT_FILES];
            else if (self.focus == 2) [self press:HIT_UPDATE];
            else [self stepRow:0 by:1];
            return;
        }
        return;
    }
    if (self.tab == TAB_LANG) {
        if (n == NAV_UP || n == NAV_DOWN || n == NAV_LEFT || n == NAV_RIGHT) { self.focus = 1 - self.focus; return; }
        if (n == NAV_OK) { [self press:HIT_LANG + self.focus]; return; }
        return;
    }
    switch (n) {
    case NAV_UP:    self.focus = (self.focus + fc - 1) % fc; return;
    case NAV_DOWN:  self.focus = (self.focus + 1) % fc; return;
    case NAV_LEFT:  [self stepRow:self.focus by:-1]; return;
    case NAV_RIGHT: [self stepRow:self.focus by:1]; return;
    case NAV_OK:    [self stepRow:self.focus by:1]; return;
    }
}

- (void)keyDown:(NSEvent *)e
{
    BOOL shift = (e.modifierFlags & NSEventModifierFlagShift) != 0;
    switch (e.keyCode) {
    case 0x30: [self nav:shift ? NAV_PREV_TAB : NAV_NEXT_TAB]; return;   /* Tab */
    case 0x21: [self nav:NAV_PREV_TAB]; return;                          /* [ */
    case 0x1e: [self nav:NAV_NEXT_TAB]; return;                          /* ] */
    case 0x24: case 0x4c: case 0x31: [self nav:NAV_OK]; return;           /* Return, Enter, Space */
    case 0x35: [self nav:NAV_BACK]; return;                              /* Escape */
    case 0x7e: [self nav:NAV_UP]; return;
    case 0x7d: [self nav:NAV_DOWN]; return;
    case 0x7b: [self nav:NAV_LEFT]; return;
    case 0x7c: [self nav:NAV_RIGHT]; return;
    case 0x23: [self nav:NAV_PLAY]; return;                              /* P */
    }
    [super keyDown:e];
}

// ---------------------------------------------------------------- desenho
static void draw_str(NSString *s, NSFont *f, NSColor *c, NSRect r, NSTextAlignment al, NSShadow *sh)
{
    if (!s.length) return;
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = al;
    ps.lineBreakMode = NSLineBreakByTruncatingTail;
    NSMutableDictionary *a = [@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps} mutableCopy];
    if (sh) a[NSShadowAttributeName] = sh;
    [s drawInRect:r withAttributes:a];
}

static void draw_wrapped(NSString *s, NSFont *f, NSColor *c, NSRect r, CGFloat spacing)
{
    if (!s.length) return;
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = spacing;
    ps.lineBreakMode = NSLineBreakByWordWrapping;
    [s drawWithRect:r options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
         attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
}

static void draw_rounded_box(NSRect r, CGFloat rad, NSColor *fill, NSColor *stroke, CGFloat lw)
{
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.5, 0.5) xRadius:rad yRadius:rad];
    if (fill) { [fill setFill]; [p fill]; }
    if (stroke && lw > 0) { [stroke setStroke]; p.lineWidth = lw; [p stroke]; }
}

- (NSImage *)sprite:(NSString *)key colors:(NSArray<NSColor *> *)cols
{
    NSImage *c = self.cache[key];
    if (c) return c;
    c = offscreen(NSMakeSize(128, 128), 1, ^{
        [[[NSGradient alloc] initWithColors:cols] drawFromCenter:NSMakePoint(64, 64) radius:0 toCenter:NSMakePoint(64, 64) radius:64 options:0];
    });
    self.cache[key] = c;
    return c;
}

- (NSImage *)coverStatic
{
    NSImage *c = self.cache[@"cover"];
    if (c) return c;
    CGFloat cw = self.coverW, H = self.bounds.size.height;
    c = offscreen(NSMakeSize(cw, H), self.scale, ^{
        NSRect cr = NSMakeRect(0, 0, cw, H);
        [c_cover() setFill]; NSRectFill(cr);
        if (self.coverBg) {
            draw_fill(self.coverBg, cr, 0.86, 0.5, 0.45);
        }
        /* vinheta quente estilo capa do launcher Windows */
        NSGradient *topGrad = [[NSGradient alloc] initWithColorsAndLocations:
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.65), 0.0,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.14), 0.28,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.30), 0.58,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.94), 0.84,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 1.00), 1.0, nil];
        [topGrad drawInRect:cr angle:90];
        NSGradient *sideGrad = [[NSGradient alloc] initWithColorsAndLocations:
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.40), 0.0,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.00), 0.22,
            rgb(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.00), 0.78,
            rgb(24 / 255.0, 18 / 255.0, 17 / 255.0, 0.88), 1.0, nil];
        [sideGrad drawInRect:cr angle:0];

        /* brilho sutil atrás do retrato do Baal */
        [[[NSGradient alloc] initWithColors:@[c_ember(0.24), c_blood(0.12), rgb(0, 0, 0, 0)]]
            drawFromCenter:NSMakePoint(cw * 0.5, 240) radius:10 toCenter:NSMakePoint(cw * 0.5, 240) radius:190 options:0];

        /* retrato do Baal centralizado (77% da largura, topo ~14.5%) */
        if (self.baalImg) {
            CGFloat bw = round(cw * 0.77), bh = round(bw * 0.96);
            NSRect br = NSMakeRect(round((cw - bw) * 0.5), 94, bw, bh);
            [self.baalImg drawInRect:br fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0
                      respectFlipped:YES hints:@{NSImageHintInterpolation: @(NSImageInterpolationHigh)}];
        }

        /* título Cinzel na base da capa */
        NSShadow *sh = [NSShadow new];
        sh.shadowColor = rgb(0, 0, 0, 0.90);
        sh.shadowOffset = NSMakeSize(0, -2);
        sh.shadowBlurRadius = 8;

        draw_str(@"Diablo II", cinzel(46, YES), c_ink(), NSMakeRect(16, 466, cw - 32, 60), NSTextAlignmentCenter, sh);
        NSAttributedString *sub = [[NSAttributedString alloc] initWithString:@"LORD OF DESTRUCTION" attributes:@{
            NSFontAttributeName: cinzel(15.5, NO),
            NSForegroundColorAttributeName: c_accent(),
            NSKernAttributeName: @2.6,
            NSShadowAttributeName: sh,
        }];
        NSSize ssz = sub.size;
        [sub drawAtPoint:NSMakePoint(round((cw - ssz.width) * 0.5), 532)];

        /* linha bronze divisória */
        NSGradient *rule = [[NSGradient alloc] initWithColors:@[c_line(0.0), c_line(0.75), c_line(0.0)]];
        [rule drawInRect:NSMakeRect(56, 566, cw - 112, 1.2) angle:0];

        NSAttributedString *badge = [[NSAttributedString alloc] initWithString:@"macOS NATIVO  ·  METAL" attributes:@{
            NSFontAttributeName: ui_font(10.5, NSFontWeightSemibold),
            NSForegroundColorAttributeName: [c_muted() colorWithAlphaComponent:0.82],
            NSKernAttributeName: @2.0,
        }];
        NSSize bsz = badge.size;
        [badge drawAtPoint:NSMakePoint(round((cw - bsz.width) * 0.5), 580)];
    });
    self.cache[@"cover"] = c;
    return c;
}

- (void)drawArrow:(NSRect)r right:(BOOL)right lit:(BOOL)lit
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat x0 = r.origin.x + 9, x1 = NSMaxX(r) - 9, y0 = r.origin.y + 8, y1 = NSMaxY(r) - 8, ym = NSMidY(r);
    if (right) { [p moveToPoint:NSMakePoint(x0, y0)]; [p lineToPoint:NSMakePoint(x1, ym)]; [p lineToPoint:NSMakePoint(x0, y1)]; }
    else       { [p moveToPoint:NSMakePoint(x1, y0)]; [p lineToPoint:NSMakePoint(x0, ym)]; [p lineToPoint:NSMakePoint(x1, y1)]; }
    [p closePath];
    [(lit ? c_accent_hi() : c_accent()) setFill];
    [p fill];
}

- (void)drawSettingRow:(DSRow *)row index:(NSInteger)k focused:(BOOL)foc
{
    NSRect r = [self rowRect:k];
    NSDictionary *ch = row.choices[(NSUInteger)row.index];
    BOOL compact = r.size.height < 44.0;
    BOOL hvRow = (self.hover >= HIT_ROW + 10 * k && self.hover <= HIT_ROW + 10 * k + 2);
    BOOL multi = row.choices.count > 1 && !row.activate;

    draw_rounded_box(r, 7, foc || hvRow ? c_panel_hi() : c_panel(),
                     foc ? c_accent() : hvRow ? c_line(0.85) : c_line(0.32), foc ? 1.5 : 1.0);

    NSRect titleR = NSMakeRect(r.origin.x + 14, compact ? r.origin.y + 4 : r.origin.y + 7, r.size.width - 274, compact ? 18 : 20);
    draw_str(row.title, ui_font(compact ? 12.5 : 13.5, NSFontWeightSemibold), c_ink(), titleR, NSTextAlignmentLeft, nil);

    NSString *note = ch[@"note"] ?: @"";
    if (note.length) {
        NSRect noteR = NSMakeRect(r.origin.x + 14, compact ? r.origin.y + 20 : r.origin.y + 26, r.size.width - 274, 16);
        draw_str(note, ui_font(compact ? 10.5 : 11.0, NSFontWeightRegular), c_muted(), noteR, NSTextAlignmentLeft, nil);
    }

    NSRect pill = NSMakeRect(NSMaxX(r) - 246, NSMidY(r) - 14, 236, 28);
    draw_rounded_box(pill, 6, c_base(), hvRow || foc ? c_line(0.75) : c_line(0.38), 1.0);

    if (multi) {
        [self drawArrow:[self rowLeftArrow:k]  right:NO  lit:self.hover == HIT_ROW + 10 * k + 0];
        [self drawArrow:[self rowRightArrow:k] right:YES lit:self.hover == HIT_ROW + 10 * k + 2];
    }
    NSRect valR = multi ? NSMakeRect(pill.origin.x + 28, pill.origin.y + 5, pill.size.width - 56, 18)
                        : NSMakeRect(pill.origin.x + 10, pill.origin.y + 5, pill.size.width - 20, 18);
    draw_str(ch[@"label"] ?: @"", ui_font(12.5, NSFontWeightMedium),
             self.hover == HIT_ROW + 10 * k + 1 || foc ? c_accent_hi() : c_ink(), valR, NSTextAlignmentCenter, nil);
}

- (NSString *)signature
{
    NSMutableString *s = [NSMutableString stringWithFormat:@"%ld|%ld|%ld|%ld|%d|%@|%.0f|%@",
                          (long)self.tab, (long)self.focus, (long)self.hover, (long)self.pressed,
                          self.keyed, self.note ?: @"", self.scale, connected_controller_name() ?: @""];
    if (self.langRow) [s appendFormat:@"|L%ld", (long)self.langRow.index];
    if (self.ctrlRow) [s appendFormat:@"|C%ld", (long)self.ctrlRow.index];
    if (self.crashRow) [s appendFormat:@"|R%ld", (long)self.crashRow.index];
    if (self.updRow) [s appendFormat:@"|U%@", self.updRow.choices[self.updRow.index][@"label"]];
    for (DSRow *r in self.videoRows) [s appendFormat:@"|V%ld%@", (long)r.index, r.choices[r.index][@"label"]];
    for (DSRow *r in self.mpRows) [s appendFormat:@"|M%ld%@", (long)r.index, r.choices[r.index][@"label"]];
    return s;
}

- (void)drawTabPlay
{
    CGFloat x = self.contentX, w = self.contentW;
    draw_str(@"Pronto para jogar", cinzel(22, YES), c_ink(), NSMakeRect(x, 82, w, 30), NSTextAlignmentLeft, nil);
    draw_str(@"Diablo II: Lord of Destruction 1.14d · Widescreen, 60 fps, controle e PT-BR integrados.",
             ui_font(12.5, NSFontWeightRegular), c_muted(), NSMakeRect(x, 114, w, 18), NSTextAlignmentLeft, nil);

    /* cartão resumo 2x3 */
    NSRect card = NSMakeRect(x, 146, w, 228);
    draw_rounded_box(card, 9, c_panel(), c_line(0.45), 1.0);

    NSString *langVal = self.langRow.choices[(NSUInteger)self.langRow.index][@"label"];
    NSString *vidVal  = self.videoSummary ? self.videoSummary() : @"Direct3D · Widescreen · 60 fps";
    NSString *padName = connected_controller_name();
    BOOL padOn = self.ctrlRow.index == 0;
    NSString *padVal = !padOn ? @"Desativado" : padName ? [NSString stringWithFormat:@"Conectado: %@", padName] : @"Ativado (aguardando)";
    NSString *grdVal = self.groundSummary ? self.groundSummary() : @"Sempre visíveis";
    NSString *mpVal  = self.mpSummary ? self.mpSummary() : @"Internet (Lista de Partidas)";
    NSString *updVal = self.updRow.choices[(NSUInteger)self.updRow.index][@"label"];

    NSArray<NSArray<NSString *> *> *cells = @[
        @[@"IDIOMA", langVal],
        @[@"VÍDEO", vidVal],
        @[@"CONTROLE", padVal],
        @[@"ITENS NO CHÃO", grdVal],
        @[@"MULTIJOGADOR", mpVal],
        @[@"ATUALIZAÇÕES", updVal],
    ];
    CGFloat cw = (w - 36) / 2.0, ch = 60.0;
    for (NSInteger i = 0; i < 6; i++) {
        NSInteger col = i % 2, row = i / 2;
        NSRect cr = NSMakeRect(card.origin.x + 14 + col * (cw + 8), card.origin.y + 14 + row * (ch + 10), cw, ch);
        draw_rounded_box(cr, 6, c_base(), c_line(0.24), 1.0);
        draw_str(cells[(NSUInteger)i][0], ui_font(10.0, NSFontWeightSemibold), c_accent(),
                 NSMakeRect(cr.origin.x + 12, cr.origin.y + 10, cr.size.width - 24, 14), NSTextAlignmentLeft, nil);
        NSColor *vc = (i == 2 && padOn && padName) ? c_accent_hi() : c_ink();
        draw_str(cells[(NSUInteger)i][1], ui_font(13.0, NSFontWeightMedium), vc,
                 NSMakeRect(cr.origin.x + 12, cr.origin.y + 28, cr.size.width - 24, 20), NSTextAlignmentLeft, nil);
    }

    /* 3 botões rápidos */
    NSArray<NSString *> *acts = @[@"Abrir Saves", @"Pasta do Jogo", @"Verificar Atualizações"];
    NSInteger codes[3] = {HIT_SAVES, HIT_FILES, HIT_UPDATE};
    for (NSInteger k = 0; k < 3; k++) {
        NSRect ar = [self actionRect:k];
        BOOL hv = self.hover == codes[k], fc = self.keyed && self.focus == k, pr = self.pressed == codes[k];
        draw_rounded_box(ar, 7, pr ? c_base() : hv || fc ? c_panel_hi() : c_panel(),
                         fc ? c_accent() : hv ? c_line(0.9) : c_line(0.45), fc ? 1.5 : 1.0);
        draw_str(acts[(NSUInteger)k], ui_font(12.5, NSFontWeightSemibold), hv || fc ? c_accent_hi() : c_ink(),
                 NSMakeRect(ar.origin.x + 8, NSMidY(ar) - 9, ar.size.width - 16, 18), NSTextAlignmentCenter, nil);
    }

    /* registro de erros */
    if (self.crashRow) [self drawSettingRow:self.crashRow index:0 focused:self.keyed && self.focus == 3];
}

- (void)drawTabLang
{
    CGFloat x = self.contentX, w = self.contentW;
    draw_str(@"Idioma do jogo", cinzel(22, YES), c_ink(), NSMakeRect(x, 82, w, 30), NSTextAlignmentLeft, nil);
    draw_str(@"Escolha o idioma dos textos, diálogos, menus e títulos de área dentro do jogo.",
             ui_font(12.5, NSFontWeightRegular), c_muted(), NSMakeRect(x, 114, w, 18), NSTextAlignmentLeft, nil);

    NSArray<NSDictionary *> *choices = self.langRow.choices;
    for (NSInteger k = 0; k < (NSInteger)choices.count; k++) {
        NSRect r = [self langCardRect:k];
        BOOL sel = self.langRow.index == k, hv = self.hover == HIT_LANG + k, fc = self.keyed && self.focus == k;
        draw_rounded_box(r, 9, sel || hv ? c_panel_hi() : c_panel(),
                         sel || fc ? c_accent() : hv ? c_line(0.85) : c_line(0.38), sel || fc ? 1.8 : 1.0);
        draw_str(choices[(NSUInteger)k][@"label"], cinzel(18, YES), sel ? c_accent_hi() : c_ink(),
                 NSMakeRect(r.origin.x + 18, r.origin.y + 18, r.size.width - 140, 26), NSTextAlignmentLeft, nil);
        draw_wrapped(choices[(NSUInteger)k][@"note"], ui_font(12.5, NSFontWeightRegular), c_muted(),
                     NSMakeRect(r.origin.x + 18, r.origin.y + 50, r.size.width - 36, 52), 3.0);
        if (sel) {
            NSRect pill = NSMakeRect(NSMaxX(r) - 104, r.origin.y + 18, 86, 24);
            draw_rounded_box(pill, 12, c_accent(), nil, 0);
            draw_str(@"ATIVO", ui_font(10.5, NSFontWeightBold), c_base(),
                     NSMakeRect(pill.origin.x, pill.origin.y + 5, pill.size.width, 14), NSTextAlignmentCenter, nil);
        }
    }

    NSRect info = NSMakeRect(x, 424, w, 78);
    draw_rounded_box(info, 8, c_panel(), c_line(0.32), 1.0);
    draw_wrapped(@"A tradução em Português (Brasil) inclui todos os 273 arquivos (diálogos revisados, tabelas de itens e os títulos de área com acentos). Ela é aplicada automaticamente em camada somente-leitura, preservando seus arquivos originais.",
                 ui_font(12.0, NSFontWeightRegular), c_muted(), NSInsetRect(info, 16, 14), 3.0);
}

- (void)drawTabVideo
{
    CGFloat x = self.contentX, w = self.contentW;
    draw_str(@"Configurações de vídeo", cinzel(20, YES), c_ink(), NSMakeRect(x, 80, w, 28), NSTextAlignmentLeft, nil);
    NSArray<DSRow *> *rows = self.activeRows;
    for (NSInteger k = 0; k < (NSInteger)rows.count; k++) {
        [self drawSettingRow:rows[(NSUInteger)k] index:k focused:self.keyed && self.focus == k];
    }
}

- (void)drawTabCtrl
{
    CGFloat x = self.contentX, w = self.contentW;
    draw_str(@"Controle (Gamepad)", cinzel(22, YES), c_ink(), NSMakeRect(x, 82, w, 30), NSTextAlignmentLeft, nil);

    NSString *pad = connected_controller_name();
    NSRect pill = NSMakeRect(x + w - 268, 84, 268, 26);
    draw_rounded_box(pill, 13, c_panel(), pad ? c_accent() : c_line(0.4), 1.0);
    draw_str(pad ? [NSString stringWithFormat:@"● %@", pad] : @"Nenhum controle detectado",
             ui_font(11.5, NSFontWeightMedium), pad ? c_accent_hi() : c_muted(),
             NSMakeRect(pill.origin.x + 12, pill.origin.y + 6, pill.size.width - 24, 15), NSTextAlignmentCenter, nil);

    if (self.ctrlRow) [self drawSettingRow:self.ctrlRow index:0 focused:self.keyed && self.focus == 0];

    /* tabela de mapeamento idêntica ao launcher Windows */
    NSRect box = NSMakeRect(x, 192, w, 388);
    draw_rounded_box(box, 9, c_panel(), c_line(0.42), 1.0);
    draw_str(@"MAPEAMENTO NO JOGO (XBOX / PLAYSTATION / MFi)", ui_font(11.0, NSFontWeightBold), c_accent(),
             NSMakeRect(box.origin.x + 16, box.origin.y + 14, box.size.width - 32, 16), NSTextAlignmentLeft, nil);

    NSArray<NSArray<NSString *> *> *map = @[
        @[@"Analógico esq. / D-Pad", @"Mover / navegar menus"],
        @[@"Analógico direito",      @"Mirar / mover cursor"],
        @[@"A  (✕)",                 @"Atacar / confirmar"],
        @[@"X  (□)",                 @"Interagir / pegar / usar"],
        @[@"B  (○)",                 @"Habilidades (S) / voltar"],
        @[@"Y  (△)",                 @"Habilidade secundária"],
        @[@"LB / RB",                @"Poção de vida / mana"],
        @[@"LT / RT",                @"Atributos (C) / Inventário (I)"],
        @[@"L3",                     @"Alternar andar / correr (R)"],
        @[@"R3 (toque / segurar)",   @"Árvore (T) / cursor livre"],
        @[@"View / Select",          @"Mapa (Tab) · +LT Missões · +A/B/X/Y F1–F4"],
        @[@"Start / Menu",           @"Pausar (Esc) · View+Start (1,5s): sair"],
    ];
    CGFloat colW = (box.size.width - 42) / 2.0, rowH = 54.0;
    for (NSInteger i = 0; i < (NSInteger)map.count; i++) {
        NSInteger col = i / 6, row = i % 6;
        NSRect cr = NSMakeRect(box.origin.x + 14 + col * (colW + 14), box.origin.y + 38 + row * (rowH + 3), colW, rowH);
        draw_rounded_box(cr, 6, c_base(), c_line(0.22), 1.0);
        draw_str(map[(NSUInteger)i][0], ui_font(12.0, NSFontWeightBold), c_accent(),
                 NSMakeRect(cr.origin.x + 10, cr.origin.y + 8, cr.size.width - 20, 16), NSTextAlignmentLeft, nil);
        draw_str(map[(NSUInteger)i][1], ui_font(11.5, NSFontWeightRegular), c_ink(),
                 NSMakeRect(cr.origin.x + 10, cr.origin.y + 27, cr.size.width - 20, 18), NSTextAlignmentLeft, nil);
    }
}

- (void)drawTabMP
{
    CGFloat x = self.contentX, w = self.contentW;
    draw_str(@"Multijogador", cinzel(22, YES), c_ink(), NSMakeRect(x, 82, w, 30), NSTextAlignmentLeft, nil);
    draw_str(@"Jogue na rede local, pela lista de partidas na internet ou via servidor online (relay).",
             ui_font(12.0, NSFontWeightRegular), c_muted(), NSMakeRect(x, 112, w, 18), NSTextAlignmentLeft, nil);
    NSArray<DSRow *> *rows = self.activeRows;
    for (NSInteger k = 0; k < (NSInteger)rows.count; k++) {
        [self drawSettingRow:rows[(NSUInteger)k] index:k focused:self.keyed && self.focus == k];
    }
}

- (void)drawRightStatic
{
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, cw = self.coverW;
    [c_base() setFill]; NSRectFill(NSMakeRect(cw, 0, W - cw, H));
    [c_line(0.50) setFill]; NSRectFill(NSMakeRect(cw, 0, 1, H));

    /* abas */
    NSArray<NSString *> *tabs = @[@"Jogar", @"Idioma", @"Vídeo", @"Controle", @"Multijogador"];
    [c_line(0.32) setFill]; NSRectFill(NSMakeRect(self.contentX, 61, self.contentW, 1));
    for (NSInteger i = 0; i < TAB_COUNT; i++) {
        NSRect tr = [self tabRect:i];
        BOOL act = self.tab == i, hv = self.hover == HIT_TAB + i;
        if (act) {
            draw_rounded_box(NSMakeRect(tr.origin.x + 2, tr.origin.y + 2, tr.size.width - 4, tr.size.height - 2),
                             6, c_panel(), c_line(0.35), 1.0);
            [c_accent() setFill];
            NSRectFill(NSMakeRect(tr.origin.x + 12, NSMaxY(tr) - 2.5, tr.size.width - 24, 2.5));
        } else if (hv) {
            draw_rounded_box(NSMakeRect(tr.origin.x + 2, tr.origin.y + 2, tr.size.width - 4, tr.size.height - 2),
                             6, [c_panel() colorWithAlphaComponent:0.55], nil, 0);
        }
        draw_str(tabs[(NSUInteger)i], ui_font(13.0, act ? NSFontWeightBold : NSFontWeightMedium),
                 act ? c_accent_hi() : hv ? c_ink() : c_muted(),
                 NSMakeRect(tr.origin.x, tr.origin.y + 11, tr.size.width, 18), NSTextAlignmentCenter, nil);
    }

    switch (self.tab) {
    case TAB_PLAY:  [self drawTabPlay]; break;
    case TAB_LANG:  [self drawTabLang]; break;
    case TAB_VIDEO: [self drawTabVideo]; break;
    case TAB_CTRL:  [self drawTabCtrl]; break;
    case TAB_MP:    [self drawTabMP]; break;
    }

    /* rodapé fixo */
    NSRect footer = NSMakeRect(cw + 1, self.footerY, W - cw - 1, H - self.footerY);
    [c_panel() setFill]; NSRectFill(footer);
    [c_line(0.50) setFill]; NSRectFill(NSMakeRect(cw + 1, self.footerY, W - cw - 1, 1));

    NSString *hint = self.note.length ? self.note : @"Setas/controle navegam · Tab ou LB/RB troca aba · Enter escolhe · P ou Start joga";
    draw_str(hint, ui_font(11.5, NSFontWeightRegular), self.note.length ? c_error() : c_muted(),
             NSMakeRect(self.contentX, self.footerY + 28, 376, 18), NSTextAlignmentLeft, nil);

    /* botão Sair */
    NSRect qr = self.quitRect;
    BOOL qh = self.hover == HIT_QUIT, qp = self.pressed == HIT_QUIT;
    draw_rounded_box(qr, 7, qp ? c_base() : qh ? c_panel_hi() : c_base(),
                     qh ? c_line(0.95) : c_line(0.50), 1.0);
    draw_str(@"Sair", ui_font(13.5, NSFontWeightSemibold), qh ? c_ink() : c_muted(),
             NSMakeRect(qr.origin.x, NSMidY(qr) - 9, qr.size.width, 18), NSTextAlignmentCenter, nil);

    /* botão Jogar (ouro em destaque) */
    NSRect pr = self.playRect;
    BOOL ph = self.hover == HIT_PLAY, pp = self.pressed == HIT_PLAY;
    draw_rounded_box(pr, 8, pp ? c_accent() : ph ? c_accent_hi() : c_accent(),
                     rgb(1.0, 0.88, 0.72, ph ? 0.9 : 0.45), 1.2);
    draw_str(@"Jogar", cinzel(18, YES), c_base(),
             NSMakeRect(pr.origin.x, NSMidY(pr) - 12, pr.size.width, 24), NSTextAlignmentCenter, nil);
}

static int frames_drawn;
- (void)drawRect:(NSRect)dirty
{
    (void)dirty;
    NSRect b = self.bounds;
    CGFloat cw = self.coverW, H = b.size.height;
    double T = self.t;
    frames_drawn++;
    if (!self.cache) self.cache = [NSMutableDictionary dictionary];
    if (![self.cache[@"scale"] isEqual:@(self.scale)]) {
        [self.cache removeAllObjects];
        self.cache[@"scale"] = @(self.scale);
    }

    /* lado esquerdo: capa estática + brasas sutis animadas */
    [self.coverStatic drawInRect:NSMakeRect(0, 0, cw, H) fromRect:NSZeroRect
                       operation:NSCompositingOperationCopy fraction:1.0 respectFlipped:YES hints:nil];
    NSImage *halo = [self sprite:@"halo" colors:@[rgb(1.0, 0.58, 0.22, 1), rgb(1.0, 0.34, 0.08, 0.28), rgb(0, 0, 0, 0)]];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect(0, 0, cw, H));
    for (int i = 0; i < 28; i++) {
        double sx = hash01(i * 3.33 + 1), sy = hash01(i * 4.21 + 9), sp = 0.35 + hash01(i * 0.91 + 5) * 0.75;
        double y = H + 10 - fmod(sy * (H + 40) + T * 24 * sp, H + 40);
        double life = 1.0 - MAX(0.0, (H - y) / H);
        double x = sx * cw + 14 * sin(T * 0.8 * sp + i);
        double a = life * (0.30 + 0.45 * fabs(sin(T * (1.8 + 1.6 * sp) + i)));
        CGFloat r = (CGFloat)(0.8 + 1.0 * sp);
        [halo drawInRect:NSMakeRect(x - r * 3.5, y - r * 3.5, r * 7, r * 7) fromRect:NSZeroRect
               operation:NSCompositingOperationSourceOver fraction:MIN(1, a * 0.42) respectFlipped:YES
                   hints:@{NSImageHintInterpolation: @(NSImageInterpolationLow)}];
        [rgb(1.0, 0.78, 0.44, MIN(1.0, a)) setFill];
        NSRectFillUsingOperation(NSMakeRect(x - r * 0.5, y - r * 0.5, r, r), NSCompositingOperationSourceOver);
    }
    [NSGraphicsContext restoreGraphicsState];

    /* lado direito em cache (redesenha só quando algo muda) */
    NSString *sig = self.signature;
    if (!self.cache[@"right"] || ![self.cache[@"rightSig"] isEqual:sig]) {
        self.cache[@"right"] = offscreen(b.size, self.scale, ^{ [self drawRightStatic]; });
        self.cache[@"rightSig"] = sig;
    }
    [(NSImage *)self.cache[@"right"] drawInRect:NSMakeRect(cw, 0, b.size.width - cw, H)
                                       fromRect:NSMakeRect(cw, 0, b.size.width - cw, H)
                                      operation:NSCompositingOperationSourceOver fraction:1.0 respectFlipped:YES hints:nil];
}
@end

// ---------------------------------------------------------------- opções & ambiente
static int notch_height(void) { if (@available(macOS 12.0, *)) return (int)NSScreen.mainScreen.safeAreaInsets.top; return 0; }

static NSArray<NSDictionary *> *lang_choices(void)
{
    return @[@{@"value": @"pt-br", @"label": @"Português (Brasil)",
               @"note": @"Tradução completa em português do Brasil com 273 arquivos embutidos: menus, itens, diálogos revisados e títulos de área com acentos."},
             @{@"value": @"en", @"label": @"Inglês (Original)",
               @"note": @"Textos e interface originais em inglês carregados diretamente dos arquivos MPQ do jogo."}];
}

static NSArray<NSDictionary *> *ctrl_choices(void)
{
    return @[@{@"value": @"on",  @"label": @"Ativado",    @"note": @"Suporte a Xbox, PlayStation e MFi via GameController"},
             @{@"value": @"off", @"label": @"Desativado", @"note": @"Usar apenas teclado e mouse dentro do jogo"}];
}

static NSArray<NSDictionary *> *ground_choices(void)
{
    return @[@{@"value": @"on",  @"label": @"Sempre visíveis",  @"note": @"Exibe nomes dos itens no chão automaticamente (padrão)"},
             @{@"value": @"off", @"label": @"Somente com Alt",  @"note": @"Mostra nomes dos itens apenas ao segurar Alt"}];
}

static NSArray<NSDictionary *> *notch_choices(void)
{
    return @[@{@"value": @"hide",   @"label": @"Abaixo do entalhe",   @"note": @"Mantém a imagem abaixo da câmera, com faixa preta lateral"},
             @{@"value": @"around", @"label": @"Ao redor do entalhe", @"note": @"Usa toda a tela, com o entalhe sobre o topo central"}];
}

static NSArray<NSDictionary *> *video_choices(void)
{
    return @[@{@"value": @"ddraw", @"label": @"DirectDraw",   @"note": @"Renderizador clássico 800×600"},
             @{@"value": @"glide", @"label": @"Glide / 3dfx", @"note": @"Gráficos 3dfx originais renderizados em Metal"},
             @{@"value": @"d3d",   @"label": @"Direct3D",     @"note": @"Recomendado: Widescreen, 60+ fps, HD e zoom"},
             @{@"value": @"gdi",   @"label": @"Modo Janela",  @"note": @"Modo -w clássico (sem cinemáticas)"}];
}

static NSArray<NSDictionary *> *view_choices(void)
{
    return @[@{@"value": @"game", @"label": @"Escolha do Jogo", @"note": @"Usa a opção salva nas configurações do jogo"},
             @{@"value": @"off",  @"label": @"Isométrico",      @"note": @"Visão clássica sem distorção de perspectiva (padrão)"},
             @{@"value": @"on",   @"label": @"Perspectiva 3D",  @"note": @"Profundidade 3D com inclinação do horizonte"}];
}

static NSArray<NSDictionary *> *scaling_choices(void)
{
    return @[@{@"value": @"sharp",  @"label": @"Nítida", @"note": @"Pixels definidos, suavizados apenas nas bordas"},
             @{@"value": @"smooth", @"label": @"Suave",  @"note": @"Filtro bilinear macio"},
             @{@"value": @"pixel",  @"label": @"Pixel",  @"note": @"Vizinho mais próximo, bordas secas"},
             @{@"value": @"crt",    @"label": @"CRT",    @"note": @"Nítida com linhas de varredura retrô"}];
}

static NSArray<NSDictionary *> *glow_choices(void)
{
    return @[@{@"value": @"off",    @"label": @"Desligado", @"note": @"Iluminação original do Glide sem bloom extra"},
             @{@"value": @"subtle", @"label": @"Sutil",     @"note": @"Brilho suave em magias e luzes no cenário"},
             @{@"value": @"strong", @"label": @"Forte",     @"note": @"Brilho intenso no cenário · HUD permanece nítido"}];
}

static NSArray<NSDictionary *> *resolution_choices(void)
{
    return @[@{@"value": @"original", @"label": @"800×600 Original", @"note": @"Renderiza em 800×600 e amplia para a tela"},
             @{@"value": @"display",  @"label": @"Tela HD",          @"note": @"Renderiza na resolução nativa da tela (mais nítido)"}];
}

static NSArray<NSDictionary *> *texture_choices(void)
{
    return @[@{@"value": @"sharp",  @"label": @"Nítidas", @"note": @"Pixels originais sem filtragem"},
             @{@"value": @"smooth", @"label": @"Suaves",  @"note": @"Sprites e terreno filtrados sem serrilhado"}];
}

static NSArray<NSDictionary *> *fps_choices(void)
{
    return @[@{@"value": @"25",      @"label": @"25 fps (Original)", @"note": @"Cadência original do jogo"},
             @{@"value": @"60",      @"label": @"60 fps",            @"note": @"Movimento fluido a 60 quadros/s (padrão)"},
             @{@"value": @"120",     @"label": @"120 fps",           @"note": @"Fluidez extra para telas de 120 Hz"},
             @{@"value": @"display", @"label": @"Taxa da Tela",      @"note": @"Acompanha a taxa de atualização do monitor"}];
}

static NSArray<NSDictionary *> *width_choices(void)
{
    return @[@{@"value": @"800",     @"label": @"4:3 Clássico",      @"note": @"Proporção original com faixas laterais"},
             @{@"value": @"display", @"label": @"Widescreen (Tela)", @"note": @"Campo de visão amplo preenchido na tela (padrão)"}];
}

static NSArray<NSDictionary *> *zoom_choices(void)
{
    return @[@{@"value": @"1",   @"label": @"Desligado", @"note": @"Zoom fixo original do jogo"},
             @{@"value": @"1.5", @"label": @"1,5×",      @"note": @"Roda do mouse ou pinça afasta até 1,5×"},
             @{@"value": @"2",   @"label": @"2×",        @"note": @"Roda do mouse ou pinça afasta até 2×"}];
}

static NSArray<NSDictionary *> *mp_choices(void)
{
    return @[@{@"value": @"internet", @"label": @"Internet (Lista)", @"note": @"Entra por lista de partidas · Battle.net abre aqui"},
             @{@"value": @"lan",      @"label": @"LAN (Clássico)",   @"note": @"TCP/IP clássico digitando o endereço do anfitrião"},
             @{@"value": @"relay",    @"label": @"Servidor Online",  @"note": @"Via servidor relay sem abrir portas no roteador"}];
}

static NSArray<NSDictionary *> *group_choice(NSString *g)
{
    return @[@{@"value": g ?: @"", @"label": g.length ? [NSString stringWithFormat:@"Privado: %@", g] : @"Público",
               @"note": g.length ? @"Somente cópias com este grupo veem suas partidas · clique para mudar"
                                 : @"Todos veem suas partidas · clique para definir um grupo privado"}];
}

static NSArray<NSDictionary *> *router_choices(void)
{
    return @[@{@"value": @"on",  @"label": @"Abrir porta (UPnP)", @"note": @"Solicita TCP/UDP 4000 ao roteador ao hospedar"},
             @{@"value": @"off", @"label": @"Manual",             @"note": @"Não altera o roteador (encaminhe a porta 4000 manualmente)"}];
}

static NSString *group_panel(NSString *current)
{
    NSAlert *a = [NSAlert new];
    a.messageText = @"Grupo da Lista de Partidas";
    a.informativeText = @"Um nome compartilhado entre seus Macs, como uma senha: apenas cópias com o mesmo grupo enxergam as partidas entre si. Deixe vazio para a lista pública.";
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
    f.stringValue = current ?: @"";
    f.placeholderString = @"ex.: nome do grupo";
    a.accessoryView = f;
    [a addButtonWithTitle:@"Salvar"];
    [a addButtonWithTitle:@"Cancelar"];
    a.window.initialFirstResponder = f;
    if ([a runModal] != NSAlertFirstButtonReturn) return nil;
    return [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSInteger index_of(NSArray<NSDictionary *> *c, NSString *v, NSInteger dflt)
{
    for (NSUInteger k = 0; k < c.count; k++) if ([c[k][@"value"] isEqualToString:v ?: @""]) return (NSInteger)k;
    return dflt;
}

static void apply(NSDictionary<NSString *, NSString *> *v)
{
    BOOL accelerated = [@[@"d3d", @"glide"] containsObject:v[@"video"]];
    setenv("D2_RENDERER", v[@"video"].UTF8String, 1);
    setenv("D2_LANG", (v[@"lang"] ?: @"pt-br").UTF8String, 1);
    setenv("D2_CONTROLLER", [v[@"controller"] isEqualToString:@"off"] ? "0" : "1", 1);
    setenv("D2_SHOW_GROUND_ITEMS", [v[@"ground_items"] isEqualToString:@"off"] ? "0" : "1", 1);
    if ([v[@"video"] isEqualToString:@"glide"] && v[@"glow"] && ![v[@"glow"] isEqualToString:@"off"])
        setenv("D2_GLIDE_GLOW", v[@"glow"].UTF8String, 1);
    else unsetenv("D2_GLIDE_GLOW");
    if (!accelerated || [v[@"view"] isEqualToString:@"game"]) unsetenv("D2_PERSPECTIVE"); else setenv("D2_PERSPECTIVE", v[@"view"].UTF8String, 1);
    if (accelerated) { setenv("D2_RESOLUTION", v[@"resolution"].UTF8String, 1); setenv("D2_TEXTURES", v[@"textures"].UTF8String, 1); }
    else { unsetenv("D2_RESOLUTION"); unsetenv("D2_TEXTURES"); }
    if (accelerated && ![v[@"fps"] isEqualToString:@"25"]) setenv("D2_FPS", v[@"fps"].UTF8String, 1); else unsetenv("D2_FPS");
    if (accelerated && ![v[@"width"] isEqualToString:@"800"]) setenv("D2_WIDTH", v[@"width"].UTF8String, 1); else unsetenv("D2_WIDTH");
    if (accelerated && v[@"zoom"] && ![v[@"zoom"] isEqualToString:@"1"]) setenv("D2_ZOOM_MAX", v[@"zoom"].UTF8String, 1); else unsetenv("D2_ZOOM_MAX");
    setenv("D2_MULTIPLAYER", (v[@"multiplayer"] ?: @"internet").UTF8String, 1);
    if (v[@"group"].length) setenv("D2_P2P_GROUP", v[@"group"].UTF8String, 1); else unsetenv("D2_P2P_GROUP");
    if ([v[@"multiplayer"] isEqualToString:@"lan"] || [v[@"multiplayer"] isEqualToString:@"relay"] || [v[@"router"] isEqualToString:@"off"])
        setenv("DS_NO_PORTMAP", "1", 1);
    else unsetenv("DS_NO_PORTMAP");
    setenv("DSR_FILTER", v[@"scaling"].UTF8String, 1);
    setenv("DS_NOTCH", v[@"notch"].UTF8String, 1);
}

static NSDictionary<NSString *, NSString *> *chosen(NSDictionary<NSString *, DSRow *> *rows)
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in rows) d[k] = rows[k].choices[(NSUInteger)rows[k].index][@"value"];
    return d;
}

@interface DSBlockTarget : NSObject
@property (copy) void (^fire)(NSInteger tag);
- (void)clicked:(NSButton *)b;
@end
@implementation DSBlockTarget
- (void)clicked:(NSButton *)b { if (self.fire) self.fire(b.tag); }
@end

// ---------------------------------------------------------------- atualizações
enum { UPD_NONE, UPD_CHECKING, UPD_CURRENT, UPD_AVAILABLE, UPD_ERROR };
static void on_main(dispatch_block_t b) { CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, b); CFRunLoopWakeUp(CFRunLoopGetMain()); }
static NSString *short_commit(NSString *c) { return c.length > 7 ? [c substringToIndex:7] : (c ?: @""); }

static NSString *update_check(NSString *updater)
{
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater, @"--check"];
    NSPipe *p = [NSPipe pipe]; t.standardOutput = p; t.standardError = [NSFileHandle fileHandleWithNullDevice];
    if (![t launchAndReturnError:nil]) return nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{ if (t.running) [t terminate]; });
    NSData *d = [p.fileHandleForReading readDataToEndOfFile]; [t waitUntilExit];
    NSString *out = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.terminationStatus != 0 || !out.length) return nil;
    if (out.length >= 40) return [out substringToIndex:40];
    return [out rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound ? out : nil;
}

static NSArray<NSDictionary *> *update_choice(int state, NSString *branch, NSString *built, NSString *latest)
{
    NSString *label = @"Indisponível", *note = @"Esta cópia não possui atualizador automático";
    switch (state) {
    case UPD_CHECKING:  label = @"Verificando…";          note = [NSString stringWithFormat:@"Consultando GitHub (%@)", branch]; break;
    case UPD_CURRENT:   label = @"Atualizado";            note = [NSString stringWithFormat:@"%@ %@", branch, short_commit(built)]; break;
    case UPD_AVAILABLE: label = @"Atualização disponível"; note = [NSString stringWithFormat:@"%@ → %@ · clique para instalar", short_commit(built), short_commit(latest)]; break;
    case UPD_ERROR:     label = @"Falha ao verificar";    note = @"Sem conexão com o GitHub · clique para tentar de novo"; break;
    }
    return @[@{@"value": @"", @"label": label, @"note": note}];
}

static NSString *update_phase(NSString *line, NSString *branch)
{
    if ([branch isEqualToString:@"release"]) {
        if ([line hasPrefix:@"== downloading "]) return [NSString stringWithFormat:@"Baixando %@ do GitHub", [line substringFromIndex:15]];
        if ([line hasPrefix:@"== unpacking"])    return @"Descompactando atualização";
        if ([line hasPrefix:@"== installing"])   return @"Instalando nova versão do app";
        return nil;
    }
    if ([line hasPrefix:@"== fetching"])   return @"Baixando atualização do GitHub";
    if ([line hasPrefix:[NSString stringWithFormat:@"== %@:", branch]]) return [@"Obtido " stringByAppendingString:[line substringFromIndex:branch.length + 4]];
    if ([line hasPrefix:@"== analysis"])   return @"Recompilando seu jogo: analisando código (1 de 4)";
    if ([line hasPrefix:@"== lifting"])    return @"Recompilando seu jogo: traduzindo para código nativo (2 de 4)";
    if ([line hasPrefix:@"== compiling"])  return @"Recompilando seu jogo: compilando (3 de 4)";
    if ([line hasPrefix:@"== installing"]) return @"Instalando novo app (4 de 4)";
    return nil;
}

static BOOL update_run(NSWindow *parent, NSString *updater, NSString *branch, NSString *logPath)
{
    NSPanel *pn = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 520, 170) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    pn.title = @"Atualizando";
    pn.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSTextField *title = [NSTextField labelWithString:@"Atualizando para a versão mais recente"];
    title.font = [NSFont boldSystemFontOfSize:14]; title.frame = NSMakeRect(20, 128, 480, 22);
    NSTextField *status = [NSTextField wrappingLabelWithString:@"Iniciando…"]; status.frame = NSMakeRect(20, 64, 480, 56);
    NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 44, 480, 12)];
    spin.indeterminate = YES; [spin startAnimation:nil];
    NSTextField *time = [NSTextField labelWithString:@"Isso leva alguns minutos. Seus saves e configurações são preservados."];
    time.font = [NSFont systemFontOfSize:11]; time.textColor = NSColor.secondaryLabelColor; time.frame = NSMakeRect(20, 14, 370, 18);
    NSButton *btn = [NSButton buttonWithTitle:@"Fechar" target:nil action:nil]; btn.frame = NSMakeRect(400, 8, 100, 30); btn.hidden = YES;
    for (NSView *x in @[title, status, spin, time, btn]) [pn.contentView addSubview:x];
    if (parent) [pn setFrameOrigin:NSMakePoint(NSMidX(parent.frame) - 260, NSMidY(parent.frame) - 85)]; else [pn center];
    [[NSFileManager defaultManager] createFileAtPath:logPath contents:nil attributes:nil];
    NSFileHandle *log = [NSFileHandle fileHandleForWritingAtPath:logPath];
    NSTask *t = [NSTask new]; t.executableURL = [NSURL fileURLWithPath:@"/bin/bash"]; t.arguments = @[updater];
    NSPipe *pipe = [NSPipe pipe]; t.standardOutput = pipe; t.standardError = pipe;
    NSMutableString *pending = [NSMutableString new], *tail = [NSMutableString new];
    pipe.fileHandleForReading.readabilityHandler = ^(NSFileHandle *h) {
        NSData *d = h.availableData; if (!d.length) return;
        [log writeData:d];
        NSString *chunk = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
        @synchronized (pending) {
            [pending appendString:chunk];
            NSRange nl;
            while ((nl = [pending rangeOfString:@"\n"]).location != NSNotFound) {
                NSString *line = [pending substringToIndex:nl.location];
                [pending deleteCharactersInRange:NSMakeRange(0, nl.location + 1)];
                [tail appendFormat:@"%@\n", line];
                if (tail.length > 600) [tail deleteCharactersInRange:NSMakeRange(0, tail.length - 600)];
                NSString *ph = update_phase(line, branch);
                if (ph) on_main(^{ status.stringValue = ph; });
            }
        }
    };
    __block BOOL ok = NO;
    __attribute__((objc_precise_lifetime)) DSBlockTarget *bt = [DSBlockTarget new];
    bt.fire = ^(NSInteger tag) { (void)tag; [NSApp stopModal]; };
    btn.target = bt; btn.action = @selector(clicked:);
    t.terminationHandler = ^(NSTask *task) {
        int code = task.terminationStatus;
        on_main(^{
            pipe.fileHandleForReading.readabilityHandler = nil; [log closeFile];
            [spin stopAnimation:nil]; spin.hidden = YES; btn.hidden = NO;
            if (code == 0) {
                ok = YES; title.stringValue = @"Atualizado";
                status.stringValue = @"A nova versão foi instalada. O aplicativo será reiniciado ao clicar em Reiniciar.";
                btn.title = @"Reiniciar";
            } else {
                NSString *last; @synchronized (pending) { last = [[tail componentsSeparatedByString:@"\n"] componentsJoinedByString:@" "]; }
                title.stringValue = @"A atualização não foi concluída";
                status.stringValue = [NSString stringWithFormat:@"Nada foi alterado se parou antes de instalar. Detalhes: %@ (%@)",
                                      logPath, last.length > 160 ? [last substringFromIndex:last.length - 160] : last];
                time.stringValue = @"";
            }
        });
    };
    if (![t launchAndReturnError:nil]) { [log closeFile]; return NO; }
    [pn makeKeyAndOrderFront:nil];
    [NSApp runModalForWindow:pn];
    [pn orderOut:nil];
    return ok;
}

static NSWindow *launch_window; static NSTimer *launch_anim;
static void launcher_edit_menu(NSString *app)
{
    NSMenu *bar = [NSMenu new];
    NSMenuItem *ai = [NSMenuItem new]; NSMenu *am = [NSMenu new]; ai.submenu = am; [bar addItem:ai];
    [am addItemWithTitle:[@"Sair do " stringByAppendingString:app] action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenuItem *ei = [NSMenuItem new]; NSMenu *em = [[NSMenu alloc] initWithTitle:@"Editar"]; ei.submenu = em; [bar addItem:ei];
    [em addItemWithTitle:@"Desfazer" action:@selector(undo:) keyEquivalent:@"z"];
    [em addItemWithTitle:@"Refazer" action:@selector(redo:) keyEquivalent:@"Z"];
    [em addItem:NSMenuItem.separatorItem];
    [em addItemWithTitle:@"Recortar" action:@selector(cut:) keyEquivalent:@"x"];
    [em addItemWithTitle:@"Copiar" action:@selector(copy:) keyEquivalent:@"c"];
    [em addItemWithTitle:@"Colar" action:@selector(paste:) keyEquivalent:@"v"];
    [em addItemWithTitle:@"Selecionar Tudo" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSApp.mainMenu = bar;
}

#define RELAY_ENV(x) "D2_" x
#define RELAY_TITLE @"Diablo II"
#define RELAY_EXE @"Game.exe"
#define RELAY_HOST_NOTE @"Crie a partida no jogo; amigos entram com este código"
#define RELAY_JOIN_NOTE @"Escolha Entrar em Partida no jogo para conectar à sala"
#define RELAY_MAGIC @"D2R1"
#define RELAY_PORT @"4000"
#include "launcher_relay.m"

void ds_launcher_game_shown(void)
{
    [launch_anim invalidate]; launch_anim = nil;
    [launch_window orderOut:nil]; launch_window = nil;
}

static NSArray<NSString *> *launcher_asset_dirs(NSString *data)
{
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    const char *envDir = getenv("DS_LAUNCHER_ASSETS");
    if (envDir && *envDir) [dirs addObject:@(envDir)];
    if (NSBundle.mainBundle.resourcePath.length)
        [dirs addObject:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"launcher"]];
    char exe[PATH_MAX]; uint32_t sz = sizeof exe;
    if (_NSGetExecutablePath(exe, &sz) == 0) {
        NSString *bin = [@(exe) stringByDeletingLastPathComponent];
        [dirs addObject:[[bin stringByAppendingPathComponent:@"../Resources/launcher"] stringByStandardizingPath]];
        [dirs addObject:[[bin stringByAppendingPathComponent:@"../../assets/launcher"] stringByStandardizingPath]];
        [dirs addObject:[[bin stringByAppendingPathComponent:@"../assets/launcher"] stringByStandardizingPath]];
    }
    [dirs addObject:[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:@"assets/launcher"]];
    [dirs addObject:[data stringByAppendingPathComponent:@"launcher"]];
    return dirs;
}

int ds_launcher_run(const char *game_dir, const char *data_dir)
{
    NSString *data = getenv("DS_LAUNCHER_HOME") ? @(getenv("DS_LAUNCHER_HOME")) : @(data_dir);
    NSString *plistPath = [data stringByAppendingPathComponent:@"launcher.plist"];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:plistPath] ?: @{};

    DSRow *lang   = [DSRow new]; lang.title = @"Idioma";           lang.choices = lang_choices();       lang.index = index_of(lang.choices, saved[@"lang"] ?: @"pt-br", 0);
    DSRow *ctrl   = [DSRow new]; ctrl.title = @"Usar controle no jogo"; ctrl.choices = ctrl_choices();  ctrl.index = index_of(ctrl.choices, saved[@"controller"] ?: @"on", 0);
    DSRow *ground = [DSRow new]; ground.title = @"Itens no chão";  ground.choices = ground_choices();   ground.index = index_of(ground.choices, saved[@"ground_items"] ?: @"on", 0);
    DSRow *video  = [DSRow new]; video.title = @"Renderizador";    video.choices = video_choices();     video.index = index_of(video.choices, saved[@"video"] ?: @"d3d", 0);
    DSRow *view   = [DSRow new]; view.title = @"Visão";            view.choices = view_choices();       view.index = index_of(view.choices, saved[@"view"] ?: @"off", 0);
    DSRow *scale  = [DSRow new]; scale.title = @"Escala";          scale.choices = scaling_choices();   scale.index = index_of(scale.choices, saved[@"scaling"], 0);
    DSRow *glow   = [DSRow new]; glow.title = @"Brilho Glide";     glow.choices = glow_choices();       glow.index = index_of(glow.choices, saved[@"glow"], 0);
    DSRow *notch  = [DSRow new]; notch.title = @"Entalhe (Notch)"; notch.choices = notch_choices();     notch.index = index_of(notch.choices, saved[@"notch"], 0);
    DSRow *res    = [DSRow new]; res.title = @"Resolução";         res.choices = resolution_choices();  res.index = index_of(res.choices, saved[@"resolution"] ?: @"display", 0);
    DSRow *texr   = [DSRow new]; texr.title = @"Texturas";         texr.choices = texture_choices();    texr.index = index_of(texr.choices, saved[@"textures"] ?: @"smooth", 0);
    DSRow *fpsr   = [DSRow new]; fpsr.title = @"Taxa de quadros";  fpsr.choices = fps_choices();        fpsr.index = index_of(fpsr.choices, saved[@"fps"] ?: @"60", 0);
    DSRow *widr   = [DSRow new]; widr.title = @"Proporção";        widr.choices = width_choices();      widr.index = index_of(widr.choices, saved[@"width"] ?: @"display", 0);
    DSRow *zoomr  = [DSRow new]; zoomr.title = @"Zoom";            zoomr.choices = zoom_choices();      zoomr.index = index_of(zoomr.choices, saved[@"zoom"] ?: @"2", 0);
    DSRow *mp     = [DSRow new]; mp.title = @"Tipo";               mp.choices = mp_choices();           mp.index = index_of(mp.choices, saved[@"multiplayer"] ?: @"internet", 0);
    DSRow *grp    = [DSRow new]; grp.title = @"Grupo";             grp.choices = group_choice(saved[@"group"]);
    DSRow *rtr    = [DSRow new]; rtr.title = @"Roteador";          rtr.choices = router_choices();      rtr.index = index_of(rtr.choices, saved[@"router"] ?: @"on", 0);
    __weak DSRow *wg = grp;
    grp.activate = ^{ NSString *g = group_panel(wg.choices[0][@"value"]); if (g) wg.choices = group_choice(g); };

    DSRow *crashRow = [DSRow new]; crashRow.title = @"Registro de Erros"; crashRow.choices = crashlog_choices();
    crashRow.index = crashlog_pref_on(saved) ? 0 : 1;

    NSMutableDictionary<NSString *, DSRow *> *rows = [@{
        @"lang": lang, @"controller": ctrl, @"ground_items": ground,
        @"video": video, @"view": view, @"resolution": res, @"textures": texr,
        @"fps": fpsr, @"width": widr, @"zoom": zoomr, @"scaling": scale,
        @"glow": glow, @"notch": notch, @"multiplayer": mp, @"group": grp,
        @"router": rtr, CRASHLOG_KEY: crashRow,
    } mutableCopy];

    const char *shot = getenv("DS_LAUNCHER_SHOT");
    if (getenv("DS_NO_LAUNCHER") && !shot) {
        if (saved.count) apply(chosen(rows));
        return 1;
    }

    __weak DSRow *wvid = video;
    BOOL (^isAccel)(void) = ^BOOL { return [@[@"d3d", @"glide"] containsObject:wvid.choices[(NSUInteger)wvid.index][@"value"]]; };
    widr.shown = fpsr.shown = view.shown = res.shown = texr.shown = zoomr.shown = isAccel;
    glow.shown = ^BOOL { return [wvid.choices[(NSUInteger)wvid.index][@"value"] isEqualToString:@"glide"]; };
    notch.shown = ^BOOL { return notch_height() > 0; };

    NSArray<DSRow *> *online = rl_rows(saved, rows, mp, game_dir);
    grp.shown = rtr.shown = ^BOOL { return !rl_on(); };

    NSString *updater = getenv("DS_UPDATER") ? @(getenv("DS_UPDATER")) : nil;
    NSString *branch = getenv("DS_UPDATE_BRANCH") ? @(getenv("DS_UPDATE_BRANCH")) : @"main";
    NSString *built = getenv("DS_BUILT_COMMIT") ? @(getenv("DS_BUILT_COMMIT")) : @"";
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:updater ?: @""]) updater = nil;
    DSRow *upd = [DSRow new]; upd.title = @"Atualizações";
    __block int ustate = updater ? UPD_CHECKING : UPD_NONE;
    __block NSString *latest = nil;
    upd.choices = update_choice(ustate, branch, built, nil);

    NSArray<NSString *> *assetDirs = launcher_asset_dirs(data);
    register_cinzel_from(assetDirs);

    DSLaunchView *v = [[DSLaunchView alloc] initWithFrame:NSMakeRect(0, 0, 1060, 670)];
    v.tab = TAB_PLAY; v.focus = 0; v.hover = v.pressed = HIT_NONE;
    v.langRow = lang; v.ctrlRow = ctrl; v.crashRow = crashRow; v.updRow = upd;
    v.videoRows = @[video, widr, fpsr, view, res, texr, scale, zoomr, ground, glow, notch];
    v.mpRows = [[@[mp] arrayByAddingObjectsFromArray:online] arrayByAddingObjectsFromArray:@[grp, rtr]];

    __weak DSRow *wwid = widr, *wfps = fpsr, *wgrd = ground, *wmp = mp, *wrtr = rtr;
    v.videoSummary = ^NSString * {
        NSString *vn = wvid.choices[(NSUInteger)wvid.index][@"label"];
        if (![@[@"d3d", @"glide"] containsObject:wvid.choices[(NSUInteger)wvid.index][@"value"]]) return vn;
        NSString *wn = wwid.index ? @"Widescreen" : @"4:3";
        NSString *fn = wfps.choices[(NSUInteger)wfps.index][@"label"];
        return [NSString stringWithFormat:@"%@ · %@ · %@", vn, wn, fn];
    };
    v.groundSummary = ^NSString * { return wgrd.choices[(NSUInteger)wgrd.index][@"label"]; };
    v.mpSummary = ^NSString * {
        if (rl_on()) return rl_summary();
        if ([wmp.choices[(NSUInteger)wmp.index][@"value"] isEqualToString:@"lan"]) return @"LAN (Clássico)";
        NSString *g = wg.choices[0][@"value"];
        return [NSString stringWithFormat:@"Internet · %@ · %@", g.length ? @"Privado" : @"Público", wrtr.index ? @"Manual" : @"UPnP"];
    };

    rlView = v;
    v.onChange = ^{ rl_refresh(); };
    if (rl_on() && rl_last_error(data))
        v.note = [@"Servidor online: " stringByAppendingString:rl_last_error(data)];

    v.onSaves = ^{
        NSString *sv = [data stringByAppendingPathComponent:@"drive_c/Users/player/Saved Games/Diablo II"];
        [NSFileManager.defaultManager createDirectoryAtPath:sv withIntermediateDirectories:YES attributes:nil error:nil];
        [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:sv]];
    };
    v.onFiles = ^{ [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@(game_dir)]]; };

    __weak DSLaunchView *wv = v; __weak DSRow *wu = upd;
    BOOL shotMode = shot != NULL;
    void (^checkUpd)(void) = ^{
        if (!updater) return;
        ustate = UPD_CHECKING; wu.choices = update_choice(ustate, branch, built, nil); wv.needsDisplay = YES;
        void (^done)(NSString *) = ^(NSString *l) {
            latest = l; ustate = !l ? UPD_ERROR : [l isEqualToString:built] ? UPD_CURRENT : UPD_AVAILABLE;
            wu.choices = update_choice(ustate, branch, built, l); wv.needsDisplay = YES;
        };
        if (shotMode) { done(update_check(updater)); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ NSString *l = update_check(updater); on_main(^{ done(l); }); });
    };
    checkUpd();

    v.onUpdate = ^{
        if (!updater) {
            NSAlert *a = [NSAlert new]; a.messageText = @"Atualizações";
            a.informativeText = @"Esta cópia foi compilada sem atualizador automático. Baixe a versão mais recente pelo GitHub Actions ou Releases.";
            [a runModal]; return;
        }
        if (ustate == UPD_CHECKING) return;
        if (ustate != UPD_AVAILABLE) { checkUpd(); return; }
        NSAlert *a = [NSAlert new];
        a.messageText = [NSString stringWithFormat:@"Atualizar para a versão mais recente (%@)?", short_commit(latest)];
        a.informativeText = @"Seus saves, arquivos do jogo e configurações serão preservados. O aplicativo será reiniciado ao concluir.";
        [a addButtonWithTitle:@"Atualizar"]; [a addButtonWithTitle:@"Cancelar"];
        if ([a runModal] != NSAlertFirstButtonReturn) return;
        NSString *logPath = [data stringByAppendingPathComponent:@"update.log"];
        if (update_run(wv.window, updater, branch, logPath)) {
            NSString *app = [[[updater stringByDeletingLastPathComponent] stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
            NSTask *o = [NSTask new]; o.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"]; o.arguments = @[@"-n", app];
            [o launchAndReturnError:nil]; [o waitUntilExit];
            exit(0);
        }
        checkUpd();
    };

    /* carrega arte embutida do launcher (fundo-capa.jpg + baal-blizzard.jpg), com fallback para art/ */
    NSImage *(^loadAsset)(NSString *) = ^NSImage *(NSString *name) {
        for (NSString *d in assetDirs) {
            NSString *p = [d stringByAppendingPathComponent:name];
            if ([NSFileManager.defaultManager fileExistsAtPath:p]) {
                NSImage *im = [[NSImage alloc] initWithContentsOfFile:p];
                if (im.size.width > 16) return im;
            }
        }
        return nil;
    };
    v.coverBg = loadAsset(@"fundo-capa.jpg");
    NSImage *baalRaw = loadAsset(@"baal-blizzard.jpg");
    if (baalRaw) v.baalImg = make_feathered_baal(baalRaw, 592, 568);
    if (!v.coverBg) {
        NSString *artHome = getenv("DS_LAUNCHER_ART") ? @(getenv("DS_LAUNCHER_ART")) : [data stringByAppendingPathComponent:@"art"];
        v.coverBg = [[NSImage alloc] initWithContentsOfFile:[artHome stringByAppendingPathComponent:@"backdrop.png"]];
    }

    if (shot) {
        if (getenv("DS_LAUNCHER_PAGE") && *getenv("DS_LAUNCHER_PAGE")) {
            int pg = atoi(getenv("DS_LAUNCHER_PAGE"));
            v.tab = (pg >= 0 && pg < TAB_COUNT) ? pg : TAB_PLAY;
            v.focus = 0;
        }
        if (getenv("DS_LAUNCHER_FOCUS")) { v.focus = atoi(getenv("DS_LAUNCHER_FOCUS")); v.keyed = YES; }
        v.t = getenv("DS_LAUNCHER_TIME") ? atof(getenv("DS_LAUNCHER_TIME")) : 4.0;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                        pixelsWide:(NSInteger)v.bounds.size.width * 2
                                                                        pixelsHigh:(NSInteger)v.bounds.size.height * 2
                                                                     bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                    colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        rep.size = v.bounds.size;
        [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(shot) atomically:YES];
        return 0;
    }

    launcher_edit_menu(@"Diablo II");
    NSWindow *w = [[NSWindow alloc] initWithContentRect:v.frame
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.titlebarAppearsTransparent = YES; w.titleVisibility = NSWindowTitleHidden;
    w.movableByWindowBackground = YES; w.title = @"Diablo II: Lord of Destruction";
    w.backgroundColor = c_cover(); w.contentView = v; [w center]; [w makeFirstResponder:v];

    __block int result = 0;
    __weak NSWindow *ww = w;
    v.onPlay = ^{ rl_play(ww, ^{ result = 1; [NSApp stopModal]; }); };
    v.onQuit = ^{ result = 0; [NSApp stopModal]; };
    [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification object:w queue:nil usingBlock:^(NSNotification *n) { (void)n; [NSApp stopModal]; }];
    if (getenv("DS_LAUNCHER_PLAY")) [w orderFront:nil];
    else { [NSApp activateIgnoringOtherApps:YES]; [w makeKeyAndOrderFront:nil]; }

    double t0 = CACurrentMediaTime();
    __block int held = 0; __block double next = 0; __block uint32_t was = 0;
    [GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
    NSTimer *anim = [NSTimer timerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *tm) {
        (void)tm;
        DSLaunchView *sv = wv; if (!sv) return;
        double t = sv.t = CACurrentMediaTime() - t0;
        GCController *ctrlObj = nil;
        if (@available(macOS 11.3, *)) ctrlObj = GCController.current;
        if (!ctrlObj) ctrlObj = GCController.controllers.firstObject;
        GCExtendedGamepad *g = ctrlObj.extendedGamepad;
        if (g && NSApp.active && sv.window.isKeyWindow) {
            float x = g.leftThumbstick.xAxis.value, y = g.leftThumbstick.yAxis.value;
            int dir = g.dpad.left.pressed || x < -0.6f ? NAV_LEFT : g.dpad.right.pressed || x > 0.6f ? NAV_RIGHT
                    : g.dpad.up.pressed || y > 0.6f ? NAV_UP : g.dpad.down.pressed || y < -0.6f ? NAV_DOWN : 0;
            if (dir != held) { held = dir; next = t + 0.38; if (dir) [sv nav:dir]; }
            else if (dir && t >= next) { next = t + 0.14; [sv nav:dir]; }
            uint32_t now = (g.buttonA.pressed ? 1u : 0) | (g.buttonB.pressed ? 2u : 0) | (g.buttonMenu.pressed ? 4u : 0)
                         | (g.leftShoulder.pressed ? 8u : 0) | (g.rightShoulder.pressed ? 16u : 0);
            uint32_t down = now & ~was; was = now;
            if (down & 1) [sv nav:NAV_OK];
            else if (down & 2) [sv nav:NAV_BACK];
            else if (down & 4) [sv nav:NAV_PLAY];
            else if (down & 8) [sv nav:NAV_PREV_TAB];
            else if (down & 16) [sv nav:NAV_NEXT_TAB];
        } else { held = 0; was = 0; }
        sv.needsDisplay = YES;
    }];
    [[NSRunLoop currentRunLoop] addTimer:anim forMode:NSRunLoopCommonModes];
    if (getenv("DS_LAUNCHER_AUTOPLAY") || getenv("DS_LAUNCHER_PLAY"))
        [[NSRunLoop currentRunLoop] addTimer:[NSTimer timerWithTimeInterval:1.5 repeats:NO block:^(NSTimer *tm) { (void)tm; if (wv.onPlay) wv.onPlay(); }] forMode:NSRunLoopCommonModes];

    [NSApp runModalForWindow:w];
    if (!result) { [anim invalidate]; [w orderOut:nil]; return 0; }

    v.onPlay = nil; v.onQuit = nil; w.ignoresMouseEvents = YES; [w makeFirstResponder:nil];
    launch_window = w; launch_anim = anim;
    NSDictionary *values = chosen(rows);
    [values writeToFile:plistPath atomically:YES];
    apply(values);
    rl_env(data);
    if (getenv("DS_LAUNCHER_DRYRUN")) {
        for (NSString *n in @[@"D2_LANG", @"D2_CONTROLLER", @"D2_SHOW_GROUND_ITEMS", @"D2_MULTIPLAYER", @"DS_NO_PORTMAP", @"D2_RELAY", @"D2_ROOM", @"D2_RELAY_CODE", @"D2_RELAY_BUILD", @"D2_RELAY_STATUS", @"D2_RELAY_NAME", @"D2_RELAY_PUBLIC", @"D2_RELAY_PASS"])
            printf("launcher: %s=%s\n", n.UTF8String, getenv(n.UTF8String) ?: "(unset)");
        printf("launcher: CRASHLOG_PRIVATE lines=%lu\n", (unsigned long)[@(getenv("CRASHLOG_PRIVATE") ?: "") componentsSeparatedByString:@"\n"].count);
        fflush(stdout);
        return 0;
    }
    return result;
}
