#include "PastePolicy.h"
#include <assert.h>
int main(void) {
    assert(QRetryFocus(.8,2,1,1));
    assert(!QRetryFocus(1.2,2,2,1));
    assert(!QRetryFocus(.8,.1,1,1));
    assert(!QRetryFocus(.8,2,.3,1));
    assert(!QRetryFocus(.8,2,1,0));
    assert(QEditor(0,1,1,0));
    assert(QEditor(1,0,0,0));
    assert(!QEditor(0,1,0,0));
    assert(!QEditor(0,0,1,0));
    assert(!QEditor(1,1,1,1));
    assert(QPasteGate(1,1,1,0,1,0)==0);
    assert(QPasteGate(1,1,1,1,1,0)==1);
    assert(QPasteGate(1,1,1,1,1,1)==-5);
    assert(QPasteGate(1,1,1,0,0,0)==1);
    assert(QPasteGate(1,1,1,0,0,1)==-6);
    assert(QPasteGate(1,1,1,0,-1,0)==-4);
    assert(QPasteGate(1,1,0,0,1,0)==-3);
    assert(QPasteGate(1,0,1,0,1,0)==-2);
    assert(QPasteGate(0,1,1,0,1,0)==-1);
    assert(QPasteGate(1,0,1,1,1,0)==-2);
}
