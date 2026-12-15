// Testes da janela inicial: variáveis de ambiente (D2_RENDERER, D2_LANG, D2_CONTROLLER, D2_SHOW_GROUND_ITEMS,
// D2_PERSPECTIVE, D2_RESOLUTION, D2_TEXTURES, D2_FPS, D2_WIDTH, D2_ZOOM_MAX, DSR_FILTER, DS_NOTCH), persistência
// em launcher.plist e renderização das 5 abas em 1060x670.
//   clang -fobjc-arc -framework AppKit -framework Metal -framework ImageIO -framework QuartzCore -framework GameController -framework CoreText -lz recomp/tests/launcher_test.m -o /tmp/launcher_test && /tmp/launcher_test
#include "../host/launcher.m"

static int fails;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); fails++; } } while (0)
static NSString *env(const char *k) { const char *v = getenv(k); return v ? @(v) : nil; }

int main(int argc, char **argv)
{
    (void)argc; (void)argv;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        /* sem arquivo salvo: nada é forçado quando DS_NO_LAUNCHER=1 */
        unsetenv("D2_RENDERER"); unsetenv("D2_PERSPECTIVE"); unsetenv("DSR_FILTER"); unsetenv("DS_NOTCH");
        unsetenv("D2_LANG"); unsetenv("D2_CONTROLLER"); unsetenv("D2_SHOW_GROUND_ITEMS");
        setenv("DS_NO_LAUNCHER", "1", 1);
        CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
        CHECK(env("D2_RENDERER") == nil && env("D2_PERSPECTIVE") == nil && env("DSR_FILTER") == nil && env("D2_LANG") == nil);

        /* configurações salvas chegam ao runtime como variáveis de ambiente */
        [@{@"video": @"gdi", @"scaling": @"crt", @"notch": @"around", @"lang": @"en", @"controller": @"off", @"ground_items": @"off"}
            writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
        CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
        CHECK([env("D2_RENDERER") isEqualToString:@"gdi"]);
        CHECK([env("DSR_FILTER") isEqualToString:@"crt"]);
        CHECK([env("DS_NOTCH") isEqualToString:@"around"]);
        CHECK([env("D2_LANG") isEqualToString:@"en"]);
        CHECK([env("D2_CONTROLLER") isEqualToString:@"0"]);
        CHECK([env("D2_SHOW_GROUND_ITEMS") isEqualToString:@"0"]);
        CHECK(env("D2_PERSPECTIVE") == nil);

        /* Direct3D e Glide com cada modo de visão */
        for (NSString *renderer in @[@"glide", @"d3d"]) for (NSString *view in @[@"off", @"on", @"game"]) {
            [@{@"video": renderer, @"view": view, @"scaling": @"sharp", @"notch": @"hide"}
                writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
            CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
            CHECK([env("D2_RENDERER") isEqualToString:renderer]);
            CHECK([view isEqualToString:@"game"] ? env("D2_PERSPECTIVE") == nil : [env("D2_PERSPECTIVE") isEqualToString:view]);
        }

        /* padrões quando apenas video=d3d foi salvo: PT-BR, controle ligado, itens no chão visíveis,
         * Widescreen, 60 fps, resolução da tela, texturas suaves, zoom 2x, visão isométrica */
        [@{@"video": @"d3d"} writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
        CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
        CHECK([env("D2_LANG") isEqualToString:@"pt-br"]);
        CHECK([env("D2_CONTROLLER") isEqualToString:@"1"]);
        CHECK([env("D2_SHOW_GROUND_ITEMS") isEqualToString:@"1"]);
        CHECK([env("D2_PERSPECTIVE") isEqualToString:@"off"]);
        CHECK([env("D2_RESOLUTION") isEqualToString:@"display"]);
        CHECK([env("D2_TEXTURES") isEqualToString:@"smooth"]);
        CHECK([env("D2_FPS") isEqualToString:@"60"]);
        CHECK([env("D2_WIDTH") isEqualToString:@"display"]);
        CHECK([env("D2_ZOOM_MAX") isEqualToString:@"2"]);

        /* opções de 3D não vazam para DirectDraw */
        [@{@"video": @"ddraw", @"view": @"on", @"resolution": @"display", @"textures": @"smooth", @"fps": @"120", @"width": @"display", @"scaling": @"sharp", @"notch": @"hide"}
            writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
        CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
        CHECK([env("D2_RENDERER") isEqualToString:@"ddraw"] && env("D2_PERSPECTIVE") == nil && env("D2_RESOLUTION") == nil && env("D2_TEXTURES") == nil && env("D2_FPS") == nil && env("D2_WIDTH") == nil);

        /* valores inválidos voltam à primeira escolha */
        [@{@"video": @"invalid", @"scaling": @"hq4x", @"notch": @"hide"}
            writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
        CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
        CHECK([env("D2_RENDERER") isEqualToString:@"ddraw"]);
        CHECK([env("DSR_FILTER") isEqualToString:@"sharp"]);

        /* brilho Glide nunca vaza para outro renderizador */
        for (NSString *renderer in @[@"glide", @"d3d", @"ddraw", @"gdi"]) for (NSString *glow in @[@"off", @"subtle", @"strong", @"invalid"]) {
            [@{@"video": renderer, @"glow": glow} writeToFile:[dir stringByAppendingPathComponent:@"launcher.plist"] atomically:YES];
            setenv("D2_GLIDE_GLOW", "strong", 1);
            CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 1);
            BOOL on = [renderer isEqualToString:@"glide"] && [@[@"subtle", @"strong"] containsObject:glow];
            CHECK(on ? [env("D2_GLIDE_GLOW") isEqualToString:glow] : env("D2_GLIDE_GLOW") == nil);
        }

        /* renderização de todas as 5 abas em 1060x670 */
        unsetenv("DS_NO_LAUNCHER");
        for (int page = 0; page < TAB_COUNT; page++) {
            NSString *shot = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"launcher-tab-%d.png", page]];
            setenv("DS_LAUNCHER_SHOT", shot.UTF8String, 1);
            char pg[8]; snprintf(pg, sizeof pg, "%d", page);
            setenv("DS_LAUNCHER_PAGE", pg, 1);
            CHECK(ds_launcher_run("/nonexistent", dir.UTF8String) == 0);
            NSImage *img = [[NSImage alloc] initWithContentsOfFile:shot];
            CHECK(img != nil);
            CHECK(img.size.width == 1060 && img.size.height == 670);
            if (getenv("KEEP_SHOTS")) printf("%s\n", shot.UTF8String);
        }
        unsetenv("DS_LAUNCHER_SHOT"); unsetenv("DS_LAUNCHER_PAGE");
        if (!getenv("KEEP_SHOTS")) [NSFileManager.defaultManager removeItemAtPath:dir error:nil];
        printf("%s: launcher settings and window\n", fails ? "FAILED" : "ok");
    }
    return fails != 0;
}
