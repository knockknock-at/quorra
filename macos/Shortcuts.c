#include "Shortcuts.h"
#include <Carbon/Carbon.h>
static QCallback notifyKey;
static EventHandlerRef handler;
static EventHotKeyRef keys[3];
static const UInt32 signature = 0x51727261;
static OSStatus handleKey(EventHandlerCallRef next, EventRef event, void *unused) {
    EventHotKeyID key = {0};
    OSStatus err = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                                    NULL, sizeof(key), NULL, &key);
    if (err || key.signature != signature || key.id >= 3 || !notifyKey)
        return eventNotHandledErr;
    notifyKey(key.id, GetEventKind(event) == kEventHotKeyPressed);
    return noErr;
}
int32_t QInstall(QCallback callback) {
    const EventTypeSpec types[] = {
        {kEventClassKeyboard,kEventHotKeyPressed},
        {kEventClassKeyboard,kEventHotKeyReleased}
    };
    notifyKey = callback;
    return InstallEventHandler(GetApplicationEventTarget(), handleKey, 2, types, NULL, &handler);
}
int32_t QRegister(uint32_t identifier) {
    const UInt32 codes[] = {kVK_F8,kVK_ANSI_J,kVK_F9};
    if (!handler || identifier >= 3) return paramErr;
    EventHotKeyID id = {signature,identifier};
    return RegisterEventHotKey(codes[identifier], (identifier == 1 ? cmdKey : controlKey) | optionKey, id,
                               GetApplicationEventTarget(), 0, &keys[identifier]);
}
void QUninstall(void) {
    notifyKey = NULL;
    for (int i=0;i<3;i++) if (keys[i]) UnregisterEventHotKey(keys[i]);
    if (handler) RemoveEventHandler(handler);
}
