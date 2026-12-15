// make_art: ícone do aplicativo e fundo do DMG com a identidade visual do launcher (theme.h + assets/launcher).
//   make_art icon <style> <letters> <out.png>
//   make_art dmg <style> <title> <out.png> <scale>
#import "theme.h"
static NSBitmapImageRep *canvas(int w, int h) { return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0]; }
static int save(NSBitmapImageRep *r, const char *p) { return [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(p) atomically:YES] ? 0 : 1; }
int main(int c, char **v) { @autoreleasepool {
    (void)c;
    [NSApplication sharedApplication];
    th_register_cinzel();
    ThStyle st = th_style(@(v[2])); NSString *t = @(v[3]);
    if (!strcmp(v[1], "icon")) {
        NSBitmapImageRep *rep = canvas(1024, 1024);
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        NSRect b = NSMakeRect(100, 100, 824, 824);
        NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:b xRadius:186 yRadius:186];
        NSImage *cover = th_launcher_asset(@"capa.png") ?: th_launcher_asset(@"fundo-capa.jpg");
        NSImage *scene = cover ?: th_scene(st, 824, 824, 1);
        NSImage *blur = th_frost(scene, 40);
        [NSGraphicsContext saveGraphicsState];
        [clip addClip];
        [th_rgb(17 / 255.0, 13 / 255.0, 12 / 255.0) setFill]; NSRectFill(b);
        th_cover(scene, b, 1.0);
        [[[NSGradient alloc] initWithColorsAndLocations:th_rgba(0, 0, 0, 0.12), 0.0, th_rgba(0, 0, 0, 0.22), 0.55, th_rgba(17 / 255.0, 13 / 255.0, 12 / 255.0, 0.78), 1.0, nil] drawInRect:b angle:-90];
        if (!cover) th_glass(NSInsetRect(b, 120, 240), 46, th_rgba(1, 1, 1, 0.08), th_accent(st, 0.5), 5, blur, b);
        [NSGraphicsContext restoreGraphicsState];
        /* moldura dourada sutil */
        NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 8, 8) xRadius:178 yRadius:178];
        rim.lineWidth = 8; [th_accent(st, 0.72) setStroke]; [rim stroke];
        if (!cover) {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = NSTextAlignmentCenter;
            NSShadow *sh = [NSShadow new]; sh.shadowColor = th_rgba(0, 0, 0, 0.85); sh.shadowBlurRadius = 24;
            NSDictionary *at = @{NSFontAttributeName: th_title_font(st, t.length > 2 ? 230 : 290), NSForegroundColorAttributeName: th_text(st), NSParagraphStyleAttributeName: ps, NSShadowAttributeName: sh};
            CGFloat h = [t sizeWithAttributes:at].height;
            [t drawInRect:NSMakeRect(100, 512 - h / 2, 824, h + 4) withAttributes:at];
        } else {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = NSTextAlignmentCenter;
            NSShadow *sh = [NSShadow new]; sh.shadowColor = th_rgba(0, 0, 0, 0.95); sh.shadowBlurRadius = 22; sh.shadowOffset = NSMakeSize(0, -4);
            NSDictionary *at = @{NSFontAttributeName: th_title_font(st, 150), NSForegroundColorAttributeName: th_accent(st, 1.0), NSParagraphStyleAttributeName: ps, NSShadowAttributeName: sh, NSKernAttributeName: @8};
            [t drawInRect:NSMakeRect(100, 150, 824, 180) withAttributes:at];
        }
        [NSGraphicsContext restoreGraphicsState];
        return save(rep, v[4]);
    }
    int sc = atoi(v[5]), W = 660, H = 420;
    NSBitmapImageRep *rep = canvas(W * sc, H * sc); rep.size = NSMakeSize(W, H);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSRect b = NSMakeRect(0, 0, W, H);
    NSImage *scene = th_launcher_asset(@"fundo-capa.jpg") ?: th_scene(st, W, H, sc);
    NSImage *soft = th_frost(scene, 320), *blur = th_frost(scene, 70);
    th_stage(st, b, soft, NSMakePoint(W / 2, 200));
    th_title(st, t, @"EDIÇÃO NATIVA  ·  PT-BR", NSMakeRect(0, 310, W, 92), 38);
    th_glass(NSMakeRect(60, 92, W - 120, 200), 14, th_rgba(24 / 255.0, 18 / 255.0, 17 / 255.0, 0.42), th_accent(st, 0.8), 1.5, blur, b);
    NSBezierPath *a = [NSBezierPath bezierPath]; CGFloat y = 190, x0 = 282, x1 = 378;
    a.lineWidth = 6; a.lineCapStyle = NSLineCapStyleRound; a.lineJoinStyle = NSLineJoinStyleRound;
    [a moveToPoint:NSMakePoint(x0, y)]; [a lineToPoint:NSMakePoint(x1, y)];
    [a moveToPoint:NSMakePoint(x1 - 22, y + 20)]; [a lineToPoint:NSMakePoint(x1, y)]; [a lineToPoint:NSMakePoint(x1 - 22, y - 20)];
    [th_accent(st, 1) setStroke]; [a stroke];
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new]; ps.alignment = NSTextAlignmentCenter;
    NSDictionary *at = @{NSFontAttributeName: th_font(st, 13.5, NO), NSForegroundColorAttributeName: th_text(st), NSParagraphStyleAttributeName: ps};
    [@"Arraste para Aplicativos, abra e solte a pasta do jogo." drawInRect:NSMakeRect(40, 56, W - 80, 22) withAttributes:at];
    [NSGraphicsContext restoreGraphicsState];
    return save(rep, v[4]);
} }
