#ifndef Q_PASTE_POLICY
#define Q_PASTE_POLICY
// 0 = ready, 1 = wait, negative = stop. Never retry an insertion.
static inline int QPasteGate(int trusted, int sameApp, int sameClipboard,
                             int held, int field, int expired) {
    if (!trusted) return -1;
    if (!sameApp) return -2;
    if (!sameClipboard) return -3;
    if (field < 0) return -4;
    if (held) return expired ? -5 : 1;
    if (!field) return expired ? -6 : 1;
    return 0;
}
// Caller checked selection range, ownership, enabled state and secure subrole.
static inline int QEditor(int setValue, int caret, int focused, int staticText) {
    return !staticText && (setValue || (caret && focused));
}
// Reject late acquisition after a click, another keystroke or app switch.
static inline int QRetryFocus(double age, double click, double key, int sameActivation) {
    return sameActivation && age >= 0 && age < 1.2 && click >= age && key >= age;
}
#endif
