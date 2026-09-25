#ifndef RED_BRIDGE_H
#define RED_BRIDGE_H
#import "settings.h"
void red_run(RedSettingsStore *store, int showSettings);
int red_diagnose(void);
void red_reset(void);
void red_request_quit(void);
#endif
