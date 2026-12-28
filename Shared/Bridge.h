#include <stdlib.h>
int HelloBPNHidden(const char *name, const char *config);
char *HelloBPNParse(const char *input);
int HelloBPNStart(int fd, const char *json, const char *options);
int HelloBPNPrepare(const char *path, const char *profile);
char *HelloBPNLogs(void);
int HelloBPNProbe(const char *json);
char *HelloBPNStats(void);
void HelloBPNStop(void);
int HelloBPNDescriptor(void);
