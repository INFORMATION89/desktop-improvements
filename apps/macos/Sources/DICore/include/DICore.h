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
char *di_focus_stats(DiFocus *state);

/* Emoji shortcodes ------------------------------------------------------ */
char *di_emoji_expand(const char *text, bool symbols, bool gifs);

/* Browser routing ------------------------------------------------------- */
char *di_browser_route(const char *url, const char *rules_json,
                       const char *default_browser);

/* Login item planning --------------------------------------------------- */
uint32_t di_login_plan(bool desired, uint32_t status, bool path_matches);
char *di_login_settings_url(void);

#ifdef __cplusplus
}
#endif

#endif /* DICORE_H */
