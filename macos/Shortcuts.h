#include <stdint.h>
typedef void (*QCallback)(uint32_t, int32_t);
int32_t QInstall(QCallback callback);
int32_t QRegister(uint32_t identifier);
void QUninstall(void);
#include "PastePolicy.h"
