// Multi-game launcher hub bridge (main.m, front_ios.m, Launcher.swift, GameMenu.swift).
#pragma once
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// True when the app bundles dm/games_catalog.json and is starting at the multi-game hub (no pending program.bin handoff).
bool dm_ios_is_hub_mode(void);

// Bitmask of on-device readiness for a catalog entry:
//   bit 0 (1): RomFS present (Documents/games/<TitleID>/RomFS.img or folder, <App>/p<N>/romfs.img, or legacy Documents/RomFS.img for Kirby)
//   bit 1 (2): Shaders present (Documents/games/<TitleID>/msl/b-*.img or .metallib, or <App>/msl/p<N>/)
//   bit 2 (4): DLC present (Documents/games/<TitleID>/aoc/ has files)
int dm_ios_game_status(int index, const char *title_id, const char *romfs_marker, const char *shader_chain);

// Selects game `index` from the hub, configures DM_PROGRAM/DM_EMBED_TAG/DM_ROMFS/DM_MSL_DIR/DM_SAVE/DM_AOC_DIR,
// and prepares dm_main's arguments (preload runs on boot_thread once startGame finishes its setenv calls). Returns false if RomFS or shaders are missing.
bool dm_ios_select_game(int index, const char *title_id, const char *romfs_marker, const char *shader_chain);

// Title ID of the currently selected hub game (recorded by dm_ios_select_game), or NULL when not in hub mode.
const char *dm_ios_selected_title_id(void);

// Asks for confirmation, then cleanly exits the running game back to the launcher hub (suspends audio, removes any
// pending program.bin, schedules a 1s tap-to-reopen notification, and exits so iOS reclaims 100% of guest RAM).
void dm_ios_return_to_hub(void);

#ifdef __cplusplus
}
#endif
