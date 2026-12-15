/* Native macOS GameController support for Diablo II 1.14d (Xbox / PlayStation / MFi).
 * Included by host/main.m after input helpers (post, mk, pos_lp, w32_set_cursor, w32_get_cursor, buttons, w32_keys).
 *
 * Mapping mirrors the Windows portable launcher:
 *   Left stick / D-pad    Walk & run in world; navigate / move cursor in menus & panels
 *   Right stick           Aim skills in world; move cursor freely in menus / inventory / R3-hold
 *   A                     Attack / primary skill (world), confirm / left click (menus/panels), skip intro
 *   X                     Interact / pick up (world), use / right click (inventory)
 *   B                     Quick skill selector (world, S), back / close / dismiss speech (Esc)
 *   Y                     Secondary right-hand skill
 *   LB / RB               Belt health / mana potion (auto-detects belt slot 1..4)
 *   LT / RT               Attributes (C) / Inventory (I)
 *   L3                    Toggle walk / run (R)
 *   R3 (tap / hold)       Skill tree (T) / free world cursor while held
 *   Select / View         Automap (Tab); chords: +LT Quests (Q), +RT Skill Tree (T), +A/B/X/Y F1..F4, +L3 Automap
 *   Start / Menu          Pause (Esc) / skip intro / dismiss speech
 */
#import <GameController/GameController.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <math.h>

extern uint8_t *G_MEM;
extern void w32_set_cursor(int x, int y);
extern void d2_ground_labels_release_for_escape(void);

enum {
    GP_ADDR_PLAYER   = 0x007a6a70u,
    GP_ADDR_PANELS   = 0x007a27c0u,
    GP_PANEL_INV     = 1,
    GP_PANEL_STATS   = 2,
    GP_PANEL_SKILLS  = 3,
    GP_PANEL_TREE    = 4,
    GP_PANEL_CHAT    = 5,
    GP_PANEL_NPC     = 8,
    GP_PANEL_PAUSE   = 9,
};

enum {
    GP_BTN_A      = 1u << 0,
    GP_BTN_B      = 1u << 1,
    GP_BTN_X      = 1u << 2,
    GP_BTN_Y      = 1u << 3,
    GP_BTN_LB     = 1u << 4,
    GP_BTN_RB     = 1u << 5,
    GP_BTN_LT     = 1u << 6,
    GP_BTN_RT     = 1u << 7,
    GP_BTN_L3     = 1u << 8,
    GP_BTN_R3     = 1u << 9,
    GP_BTN_VIEW   = 1u << 10,
    GP_BTN_MENU   = 1u << 11,
    GP_BTN_UP     = 1u << 12,
    GP_BTN_DOWN   = 1u << 13,
    GP_BTN_LEFT   = 1u << 14,
    GP_BTN_RIGHT  = 1u << 15,
};

static int gp_peek32(uint32_t addr, uint32_t *out)
{
    if (!G_MEM || addr < 0x10000u || addr > 0xfffffff0u) return 0;
    mach_vm_size_t got = 0;
    return mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)(uintptr_t)(G_MEM + addr), 4,
                                  (mach_vm_address_t)(uintptr_t)out, &got) == KERN_SUCCESS && got == 4;
}

static int gp_peek8(uint32_t addr, uint8_t *out)
{
    if (!G_MEM || addr < 0x10000u || addr > 0xfffffff8u) return 0;
    mach_vm_size_t got = 0;
    return mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)(uintptr_t)(G_MEM + addr), 1,
                                  (mach_vm_address_t)(uintptr_t)out, &got) == KERN_SUCCESS && got == 1;
}

static int gp_panel_active(int idx)
{
    uint32_t v = 0;
    return gp_peek32(GP_ADDR_PANELS + (uint32_t)idx * 4u, &v) && v != 0;
}

static int gp_can_walk(uint32_t player)
{
    if (!player) return 0;
    static const int blocking[] = {1, 2, 3, 4, 5, 8, 9, 11, 12, 14, 15, 20, 22, 23, 25, 26, 33, 36, 37};
    for (size_t k = 0; k < sizeof blocking / sizeof *blocking; k++) {
        if (gp_panel_active(blocking[k])) return 0;
    }
    return 1;
}

/* Auto-detect belt health (587..591) or mana (592..596) or rejuvenation (515..516) potion slot 1..4 */
static uint8_t gp_potion_vk(uint32_t player, int mana)
{
    uint32_t inv = 0, sig = 0, ngrids = 0, grids = 0, items = 0;
    uint8_t bw = 0, bh = 0;
    if (!gp_peek32(player + 0x60u, &inv) || !inv) return mana ? '2' : '1';
    if (!gp_peek32(inv, &sig) || sig != 0x01020304u) return mana ? '2' : '1';
    if (!gp_peek32(inv + 0x18u, &ngrids) || ngrids < 2) return mana ? '2' : '1';
    if (!gp_peek32(inv + 0x14u, &grids) || !grids) return mana ? '2' : '1';
    uint32_t belt = grids + 0x10u;
    if (!gp_peek8(belt + 8u, &bw) || !gp_peek8(belt + 9u, &bh) || (uint32_t)bw * bh < 4u) return mana ? '2' : '1';
    if (!gp_peek32(belt + 0x0cu, &items) || !items) return mana ? '2' : '1';

    uint32_t ids[4] = {0xffffffffu, 0xffffffffu, 0xffffffffu, 0xffffffffu};
    for (int col = 0; col < 4; col++) {
        uint32_t item = 0, kind = 0, txt = 0;
        if (gp_peek32(items + (uint32_t)col * 4u, &item) && item &&
            gp_peek32(item, &kind) && kind == 4u &&
            gp_peek32(item + 4u, &txt)) {
            ids[col] = txt;
        }
    }
    uint32_t lo = mana ? 592u : 587u, hi = mana ? 596u : 591u;
    for (int col = 0; col < 4; col++) if (ids[col] >= lo && ids[col] <= hi) return (uint8_t)('1' + col);
    for (int col = 0; col < 4; col++) if (ids[col] == 515u || ids[col] == 516u) return (uint8_t)('1' + col);
    return mana ? '2' : '1';
}

static void gp_send_vk(uint8_t vk)
{
    if (vk == 0x1b) d2_ground_labels_release_for_escape();
    uint32_t scan = 0;
    for (int k = 0; k < 128; k++) if (keymap[k].vk == vk) { scan = keymap[k].scan; break; }
    uint32_t lp = 1u | (scan << 16);
    w32_keys[vk] = 0x80;
    post(0x100, vk, lp);
    w32_keys[vk] = 0;
    post(0x101, vk, lp | 0xc0000000u);
}

static void gp_move_to(int x, int y, int mw, int mh)
{
    if (x < 0) x = 0; else if (x >= mw) x = mw - 1;
    if (y < 0) y = 0; else if (y >= mh) y = mh - 1;
    w32_set_cursor(x, y);
    vcur_x = x; vcur_y = y;
    post(0x200, mk(), ((uint32_t)y << 16) | ((uint32_t)x & 0xffffu));
}

static int gp_stick(float ix, float iy, float *ox, float *oy)
{
    /* GCController Y is +up, screen Y is +down */
    float x = ix, y = -iy;
    float mag = hypotf(x, y);
    const float dz = 0.23f;
    if (mag <= dz) { *ox = 0; *oy = 0; return 0; }
    float scale = fminf(1.0f, (mag - dz) / (1.0f - dz)) / mag;
    *ox = x * scale; *oy = y * scale;
    return 1;
}

typedef struct {
    int enabled;
    int armed;
    int using_pad;
    uint32_t prev;
    int left_down, right_down;
    int view_used;
    double r3_down_at;
    int r3_cursor_mode;
    float aim_x, aim_y;
    int has_aim;
    float frac_x, frac_y;
    int inv_was_open;
    int tree_was_open;
    int pause_dir_held;
    double last_t;
} D2Gamepad;

static D2Gamepad gp_state;

static void gp_release_all(void)
{
    if (gp_state.left_down) {
        buttons &= ~1u; w32_keys[1] = 0;
        post(0x202, mk(), pos_lp());
        gp_state.left_down = 0;
    }
    if (gp_state.right_down) {
        buttons &= ~2u; w32_keys[2] = 0;
        post(0x205, mk(), pos_lp());
        gp_state.right_down = 0;
    }
    gp_state.using_pad = 0;
    gp_state.armed = 0;
    gp_state.prev = 0;
    gp_state.view_used = 0;
    gp_state.r3_down_at = 0;
    gp_state.r3_cursor_mode = 0;
    gp_state.frac_x = gp_state.frac_y = 0;
    gp_state.pause_dir_held = 0;
}

static void d2_gamepad_on_mouse_move(void)
{
    if (gp_state.using_pad || gp_state.left_down || gp_state.right_down) gp_release_all();
}

static void gp_set_mouse(int want_left, int want_right)
{
    if (want_left && !gp_state.left_down) {
        buttons |= 1u; w32_keys[1] = 0x80;
        post(0x201, mk(), pos_lp());
        gp_state.left_down = 1;
    } else if (!want_left && gp_state.left_down) {
        buttons &= ~1u; w32_keys[1] = 0;
        post(0x202, mk(), pos_lp());
        gp_state.left_down = 0;
    }
    if (want_right && !gp_state.right_down) {
        buttons |= 2u; w32_keys[2] = 0x80;
        post(0x204, mk(), pos_lp());
        gp_state.right_down = 1;
    } else if (!want_right && gp_state.right_down) {
        buttons &= ~2u; w32_keys[2] = 0;
        post(0x205, mk(), pos_lp());
        gp_state.right_down = 0;
    }
}

static uint32_t gp_read_buttons(GCExtendedGamepad *g)
{
    uint32_t b = 0;
    if (g.buttonA.pressed) b |= GP_BTN_A;
    if (g.buttonB.pressed) b |= GP_BTN_B;
    if (g.buttonX.pressed) b |= GP_BTN_X;
    if (g.buttonY.pressed) b |= GP_BTN_Y;
    if (g.leftShoulder.pressed) b |= GP_BTN_LB;
    if (g.rightShoulder.pressed) b |= GP_BTN_RB;
    if (g.leftTrigger.value > 0.25f) b |= GP_BTN_LT;
    if (g.rightTrigger.value > 0.25f) b |= GP_BTN_RT;
    if (g.leftThumbstickButton.pressed) b |= GP_BTN_L3;
    if (g.rightThumbstickButton.pressed) b |= GP_BTN_R3;
    if (g.buttonOptions.pressed) b |= GP_BTN_VIEW;
    if (g.buttonMenu.pressed) b |= GP_BTN_MENU;
    if (g.dpad.up.pressed) b |= GP_BTN_UP;
    if (g.dpad.down.pressed) b |= GP_BTN_DOWN;
    if (g.dpad.left.pressed) b |= GP_BTN_LEFT;
    if (g.dpad.right.pressed) b |= GP_BTN_RIGHT;
    return b;
}

static void gp_tick(void)
{
    if (!gp_state.enabled || !game_hwnd || !win) return;
    if (!NSApp.active || !win.visible) {
        if (gp_state.using_pad || gp_state.left_down || gp_state.right_down) gp_release_all();
        return;
    }
    GCController *ctrl = nil;
    if (@available(macOS 11.3, *)) ctrl = GCController.current;
    if (!ctrl) ctrl = GCController.controllers.firstObject;
    GCExtendedGamepad *g = ctrl ? ctrl.extendedGamepad : nil;
    if (!g) {
        if (gp_state.using_pad || gp_state.left_down || gp_state.right_down) gp_release_all();
        return;
    }

    double now = CACurrentMediaTime();
    float dt = gp_state.last_t > 0 ? (float)fmin(0.05, now - gp_state.last_t) : 0.016f;
    gp_state.last_t = now;

    uint32_t cur = gp_read_buttons(g);
    float lx = 0, ly = 0, rx = 0, ry = 0;
    int l_act = gp_stick(g.leftThumbstick.xAxis.value, g.leftThumbstick.yAxis.value, &lx, &ly);
    int r_act = gp_stick(g.rightThumbstick.xAxis.value, g.rightThumbstick.yAxis.value, &rx, &ry);

    /* D-pad also drives movement/navigation when View modifier is not held */
    int view_mod = (cur & GP_BTN_VIEW) != 0;
    int menu_mod = (cur & GP_BTN_MENU) != 0;
    if (!l_act && !view_mod) {
        float dx = ((cur & GP_BTN_RIGHT) ? 1.0f : 0.0f) - ((cur & GP_BTN_LEFT) ? 1.0f : 0.0f);
        float dy = ((cur & GP_BTN_DOWN) ? 1.0f : 0.0f) - ((cur & GP_BTN_UP) ? 1.0f : 0.0f);
        if (dx != 0 || dy != 0) {
            float m = hypotf(dx, dy);
            lx = dx / m; ly = dy / m; l_act = 1;
        }
    }

    if (!gp_state.armed) {
        if (cur == 0 && !l_act && !r_act) gp_state.armed = 1;
        return;
    }

    uint32_t prev = gp_state.prev;
    uint32_t pressed = cur & ~prev;
    uint32_t released = prev & ~cur;
    gp_state.prev = cur;

    if (cur || l_act || r_act) gp_state.using_pad = 1;
    if (!gp_state.using_pad) return;

    uint32_t mw = 800, mh = 600;
    dsr_mode_size(&mw, &mh);
    if (mw < 320 || mh < 200) { mw = 800; mh = 600; }

    uint32_t player = 0;
    gp_peek32(GP_ADDR_PLAYER, &player);
    int playing = player != 0;
    int world = gp_can_walk(player);
    int paused = playing && gp_panel_active(GP_PANEL_PAUSE);
    int in_inv = playing && gp_panel_active(GP_PANEL_INV);
    int in_tree = playing && gp_panel_active(GP_PANEL_TREE);
    int in_npc = playing && gp_panel_active(GP_PANEL_NPC);

    /* Center cursor neatly when opening Inventory or Skill Tree */
    if (in_inv && !gp_state.inv_was_open) {
        int lim = (int)(mw < 800 ? mw : 800);
        gp_move_to((int)mw / 2 + lim / 4, (int)mh * 5 / 8, (int)mw, (int)mh);
    }
    gp_state.inv_was_open = in_inv;

    if (in_tree && !gp_state.tree_was_open) {
        gp_move_to((int)(3 * mw / 4), (int)(mh / 2), (int)mw, (int)mh);
    }
    gp_state.tree_was_open = in_tree;

    /* R3: tap opens Skill Tree (T); hold enables free cursor in world */
    if (pressed & GP_BTN_R3) {
        gp_state.r3_down_at = now;
        gp_state.r3_cursor_mode = 0;
    }
    if (cur & GP_BTN_R3) {
        if ((now - gp_state.r3_down_at) >= 0.25 || r_act) gp_state.r3_cursor_mode = 1;
    }
    if (released & GP_BTN_R3) {
        if (!gp_state.r3_cursor_mode && playing && !paused && !view_mod) gp_send_vk('T');
        gp_state.r3_cursor_mode = 0;
    }

    /* View / Select chords */
    if (view_mod) {
        uint32_t chord_btns = cur & ~GP_BTN_VIEW;
        if (chord_btns) gp_state.view_used = 1;
        if (playing && !menu_mod) {
            if (pressed & GP_BTN_LT) gp_send_vk('Q');          /* Quests */
            if (pressed & GP_BTN_RT) gp_send_vk('T');          /* Skill Tree */
            if (pressed & GP_BTN_A) gp_send_vk(0x70);          /* F1 */
            if (pressed & GP_BTN_B) gp_send_vk(0x71);          /* F2 */
            if (pressed & GP_BTN_X) gp_send_vk(0x72);          /* F3 */
            if (pressed & GP_BTN_Y) gp_send_vk(0x73);          /* F4 */
            if (pressed & GP_BTN_L3) gp_send_vk(0x09);         /* Automap (Tab) */
            if (pressed & GP_BTN_LEFT) gp_send_vk('1');
            if (pressed & GP_BTN_UP) gp_send_vk('2');
            if (pressed & GP_BTN_RIGHT) gp_send_vk('3');
            if (pressed & GP_BTN_DOWN) gp_send_vk('4');
        }
    } else if (released & GP_BTN_VIEW) {
        if (!gp_state.view_used && playing && !paused) gp_send_vk(0x09);   /* Automap (Tab) */
        gp_state.view_used = 0;
    }

    /* Start / Menu: Pause / skip intro / dismiss speech (release triggers if not held with View) */
    if ((pressed & GP_BTN_MENU) && !view_mod) {
        gp_set_mouse(0, 0);
        gp_send_vk(0x1b);
        return;
    }

    /* Global gameplay shortcuts (when playing and not paused/chorded) */
    if (playing && !paused && !view_mod && !menu_mod) {
        if (pressed & GP_BTN_LB) gp_send_vk(gp_potion_vk(player, 0));
        if (pressed & GP_BTN_RB) gp_send_vk(gp_potion_vk(player, 1));
        if (pressed & GP_BTN_LT) { gp_set_mouse(0, 0); gp_send_vk('C'); }
        if (pressed & GP_BTN_RT) { gp_set_mouse(0, 0); gp_send_vk('I'); }
        if ((pressed & GP_BTN_L3) && world) gp_send_vk('R');
    }

    /* B button: quick skill selector in open world, Esc/Back everywhere else */
    if ((pressed & GP_BTN_B) && !view_mod && !menu_mod) {
        gp_set_mouse(0, 0);
        if (world && !gp_state.r3_cursor_mode) gp_send_vk('S');
        else gp_send_vk(0x1b);
        return;
    }

    /* Pause menu navigation with left stick / D-pad */
    if (paused && !r_act) {
        int dir = l_act ? (fabsf(ly) >= fabsf(lx) ? (ly < 0 ? 1 : 2) : (lx < 0 ? 3 : 4)) : 0;
        if (dir && dir != gp_state.pause_dir_held) {
            gp_send_vk(dir == 1 ? 0x26 : dir == 2 ? 0x28 : dir == 3 ? 0x25 : 0x27);
        }
        gp_state.pause_dir_held = dir;
        if ((pressed & GP_BTN_A) && !view_mod) { gp_send_vk(0x0d); return; }
        gp_set_mouse(0, 0);
        return;
    }
    gp_state.pause_dir_held = 0;

    /* Cursor & world action logic */
    int want_left = 0, want_right = 0;
    int free_cursor = !world || gp_state.r3_cursor_mode || in_npc;

    if (free_cursor) {
        float sx = r_act ? rx : (l_act ? lx : 0.0f);
        float sy = r_act ? ry : (l_act ? ly : 0.0f);
        if (sx != 0 || sy != 0) {
            int cx = 0, cy = 0; w32_get_cursor(&cx, &cy);
            float gain = (float)mh * 0.625f * dt;
            float dx = sx * gain + gp_state.frac_x;
            float dy = sy * gain + gp_state.frac_y;
            int idx = (int)dx, idy = (int)dy;
            gp_state.frac_x = dx - (float)idx;
            gp_state.frac_y = dy - (float)idy;
            if (idx || idy) gp_move_to(cx + idx, cy + idy, (int)mw, (int)mh);
        } else {
            gp_state.frac_x = gp_state.frac_y = 0;
        }
        if (!view_mod && !menu_mod) {
            want_left = (cur & GP_BTN_A) != 0;
            want_right = (cur & (in_inv ? GP_BTN_X : GP_BTN_Y)) != 0;
            if (!playing && (cur & GP_BTN_X)) want_right = 1;
        }
    } else {
        /* Open world gameplay: left stick walks, right stick aims, A=primary, Y=secondary, X=interact */
        if (r_act) { gp_state.aim_x = rx; gp_state.aim_y = ry; gp_state.has_aim = 1; }
        else if (l_act) { gp_state.aim_x = lx; gp_state.aim_y = ly; gp_state.has_aim = 1; }

        int hx = (int)mw / 2;
        int hy = (int)(mh * 46 / 100);
        int a_down = !view_mod && !menu_mod && (cur & GP_BTN_A);
        int y_down = !view_mod && !menu_mod && (cur & GP_BTN_Y);
        int x_down = !view_mod && !menu_mod && (cur & GP_BTN_X);

        if (a_down || y_down || x_down) {
            float ax = gp_state.has_aim ? gp_state.aim_x : 0.0f;
            float ay = gp_state.has_aim ? gp_state.aim_y : 1.0f;
            float m = hypotf(ax, ay); if (m < 0.01f) { ax = 0; ay = 1; m = 1; }
            float radius = x_down ? (float)mh * 0.14f : (float)mh * 0.28f;
            gp_move_to(hx + (int)(ax / m * radius), hy + (int)(ay / m * radius), (int)mw, (int)mh);
            want_left = a_down || x_down;
            want_right = y_down;
        } else if (l_act) {
            float m = hypotf(lx, ly); if (m < 0.01f) m = 1.0f;
            float radius = (float)mh * 0.24f;
            gp_move_to(hx + (int)(lx / m * radius), hy + (int)(ly / m * radius), (int)mw, (int)mh);
            want_left = 1;
        } else if (r_act) {
            float m = hypotf(rx, ry); if (m < 0.01f) m = 1.0f;
            float radius = (float)mh * 0.26f;
            gp_move_to(hx + (int)(rx / m * radius), hy + (int)(ry / m * radius), (int)mw, (int)mh);
        }
    }

    gp_set_mouse(want_left, want_right);
}

static void d2_gamepad_start(void)
{
    static dispatch_source_t timer;
    if (timer) return;
    const char *env = getenv("D2_CONTROLLER");
    gp_state.enabled = !env || strcmp(env, "0") != 0;
    if (!gp_state.enabled) return;
    [GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 16 * NSEC_PER_MSEC, 4 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{ gp_tick(); });
    dispatch_resume(timer);
    fprintf(stderr, "Diablo2Native: gamepad controller support enabled\n");
}
