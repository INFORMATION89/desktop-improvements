#ifndef DICORE_H
#define DICORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Every char* result is owned by the caller and must be freed with
 * di_string_free(). */
char *di_version(void);
void di_string_free(char *pointer);

/* Config ---------------------------------------------------------------- */
char *di_config_default_json(void);
char *di_config_load_json(const char *path);
char *di_config_save(const char *path, const char *config_json);

/* Focus engine ---------------------------------------------------------- */
typedef struct DiFocus DiFocus;

DiFocus *di_focus_new(const char *config_json);
void di_focus_free(DiFocus *state);
char *di_focus_mouse_move(DiFocus *state, double x, double y, uint64_t now_ms,
                         const char *hit_json);
char *di_focus_tick(DiFocus *state, uint64_t now_ms, const char *hit_json);
char *di_focus_mouse_down(DiFocus *state, uint64_t now_ms, const char *hit_json);
void di_focus_set_focused(DiFocus *state, const char *hit_json);
void di_focus_set_suppressed(DiFocus *state, bool suppressed);
void di_focus_set_config(DiFocus *state, const char *config_json);
int64_t di_focus_next_deadline(DiFocus *state, uint64_t now_ms);

/* Emoji shortcodes ------------------------------------------------------ */
char *di_emoji_expand(const char *text, bool symbols, bool gifs);

/* Browser routing ------------------------------------------------------- */
char *di_browser_route(const char *url, const char *rules_json,
                       const char *default_browser);

/* Login item planning --------------------------------------------------- */
uint32_t di_login_plan(bool desired, uint32_t status, bool path_matches);

/* Window keeper (macOS) -------------------------------------------------- */
typedef struct DiWindowKeeper DiWindowKeeper;

DiWindowKeeper *di_window_keeper_new(const char *config_json);
void di_window_keeper_free(DiWindowKeeper *state);
void di_window_keeper_set_config(DiWindowKeeper *state, const char *config_json);
char *di_window_keeper_observe(DiWindowKeeper *state, const char *frame_json,
                               const char *visible_json);
char *di_window_arrange(const char *frames_json, const char *bounds_json,
                        double gap);

/* Wallpaper ------------------------------------------------------------- */
char *di_wallpaper_choose(const char *config_json, uint32_t now_minutes,
                          uint64_t epoch_minutes, bool is_dark,
                          const char *light_files_json,
                          const char *dark_files_json, uint64_t seed);
char *di_wallpaper_filter(const char *files_json, const char *exclude_json);
/* last may be NULL. */
char *di_wallpaper_bag_next(const char *files_json, const char *bag_json,
                            const char *last, uint64_t seed);
char *di_solar_times(double latitude, double longitude, uint32_t day_of_year,
                     int32_t utc_offset_minutes);

#ifdef __cplusplus
}
#endif

#endif /* DICORE_H */
