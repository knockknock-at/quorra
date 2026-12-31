"""No implicit commit. A preview is bound to its starting Windows focus."""
from dataclasses import dataclass
from enum import Enum, auto

class Phase(Enum):
    IDLE = auto()
    STARTING = auto()
    RECORDING = auto()
    PROCESSING = auto()
    PREVIEW = auto()
    RELEASING = auto()

def safe_text(value):
    # One line only. Never synthesize Tab, Enter, Escape or control characters.
    return ''.join(ch for ch in value if ch.isprintable()).strip()

def events(text):
    data = safe_text(text).encode('utf-16-le')
    for i in range(0, len(data), 2):
        unit = int.from_bytes(data[i:i+2], 'little')
        yield unit, 4
        yield unit, 6

@dataclass
class Session:
    phase: Phase = Phase.IDLE
    target: tuple | None = None
    text: str = ''
    generation: int = 0
    expires: float = 0

    def reset(self):
        self.generation += 1
        self.phase = Phase.IDLE
        self.text = ''
        self.target = None
        self.expires = 0

    def start(self, target):
        self.reset()
        if target:
            self.target = target
            self.phase = Phase.STARTING
        return self.generation

    def preview(self, generation, text, now, timeout=45):
        if self.generation != generation or self.phase != Phase.PROCESSING:
            return False
        self.text = safe_text(text)
        if not self.text or len(self.text) > 12000:
            self.reset()
            return False
        self.phase = Phase.PREVIEW
        self.expires = now + timeout
        return True

    def confirm(self, now):
        if self.phase == Phase.PREVIEW and now < self.expires:
            self.phase = Phase.RELEASING
            self.expires = now + 2

    def take(self, target, now, held):
        if self.phase != Phase.RELEASING:
            return ''
        if now >= self.expires or not target or self.target != target:
            self.reset()
            return ''
        if held:
            return ''
        result = self.text
        self.reset()
        return result
