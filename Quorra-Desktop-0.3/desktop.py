"""Windows desktop dictation. No clipboard, keystroke hooks or transcript files."""
import ctypes as C
from ctypes import wintypes as W
import os
from queue import Queue, Empty
from threading import Thread, Event
from time import monotonic, sleep
import win32api as api
import win32gui as gui
import win32con as con
from logic import Phase, Session, events
from speech_local import model, decode, RATE

user = C.WinDLL("user32", use_last_error=True)
class FocusInfo(C.Structure):
    _fields_ = [('size', W.DWORD), ('flags', W.DWORD)] + [
        (name, W.HWND) for name in ('active','focus','capture','menu','move','caret')
    ] + [('rect', W.RECT)]

class Keyboard(C.Structure):
    _fields_ = [('vk', W.WORD), ('scan', W.WORD), ('flags', W.DWORD),
                ('time', W.DWORD), ('extra', C.c_size_t)]

class Payload(C.Union):
    _fields_ = [('key', Keyboard), ('padding', C.c_byte * 32)]

class Input(C.Structure):
    _fields_ = [('kind', W.DWORD), ('payload', Payload)]

user.GetGUIThreadInfo.argtypes = [W.DWORD, C.POINTER(FocusInfo)]
user.SendInput.argtypes = [W.UINT, C.POINTER(Input), C.c_int]
user.RegisterHotKey.argtypes = [W.HWND, C.c_int, W.UINT, W.UINT]
user.UnregisterHotKey.argtypes = [W.HWND, C.c_int]
user.GetAsyncKeyState.restype = C.c_short

def focus():
    info = FocusInfo()
    info.size = C.sizeof(info)
    if not user.GetGUIThreadInfo(0, C.byref(info)) or not info.active or not info.focus:
        return None
    if info.menu or info.move or info.active != gui.GetForegroundWindow():
        return None
    return info.active, info.focus

def held():
    return any(user.GetAsyncKeyState(vk) & 0x8000 for vk in (16,17,18,91,92,0x77))

def insert(text, target):
    pairs = list(events(text))
    batch = (Input * len(pairs))()
    for item, (unit, flags) in zip(batch, pairs):
        item.kind = 1
        item.payload.key = Keyboard(0, unit, flags, 0, 0)
    if not pairs or held() or focus() != target:
        return False
    return user.SendInput(len(batch), batch, C.sizeof(Input)) == len(batch)

def record(generation, done, cancel, messages):
    def post(kind, value=''):
        if not cancel.is_set():
            messages.put((generation, kind, value))
    try:
        import numpy as np
        import sounddevice as sd
        device = os.getenv("QUORRA_MIC")
        blocks = []
        with sd.InputStream(device=int(device) if device else None, samplerate=RATE,
                            channels=1, dtype='float32', blocksize=800) as stream:
            post('ready')
            for _ in range(600):
                if cancel.is_set():
                    return
                chunk, overflow = stream.read(800)
                if overflow:
                    post('error', '録音が途切れました。もう一度お試しください。')
                    return
                blocks.append(chunk[:,0].copy())
                if done.is_set():
                    break
        if cancel.is_set():
            return
        post('processing')
        audio = np.concatenate(blocks)
        if len(audio) < RATE//4 or float(np.max(np.abs(audio))) < .001:
            post('error', '音声が短いか、入力音量が小さすぎます。')
            return
        engine = model('small')
        if not cancel.is_set():
            post('result', decode(engine, audio))
    except Exception as exc:
        print('Audio / model error:', repr(exc), flush=True)
        post('error', '認識できません。起動画面のエラーを確認してください。')

TRAY = con.WM_USER + 21
HOTKEY = 0x0312

class Desktop:
    def __init__(self):
        self.session = Session()
        self.messages = Queue()
        self.cancel = Event()
        self.worker = None
        self.running = True
        self.hide_at = 0
        self.commands = Queue()
        self.inst = api.GetModuleHandle(None)
        wc = gui.WNDCLASS()
        wc.hInstance = self.inst
        wc.lpszClassName = 'QuorraDictation03'
        wc.lpfnWndProc = self.handle
        gui.RegisterClass(wc)
        self.hwnd = gui.CreateWindow(wc.lpszClassName, 'Quorra', 0, 0,0,0,0,0,0,self.inst,None)
        self.panel = gui.CreateWindowEx(0x08000000 | con.WS_EX_TOOLWINDOW | con.WS_EX_TOPMOST,
            'STATIC', '', con.WS_POPUP | con.WS_BORDER | 0x80, 0,0,500,160,0,0,self.inst,None)
        gdi = C.WinDLL("gdi32")
        gdi.CreateFontW.restype = W.HFONT
        gdi.CreateFontW.argtypes = [C.c_int]*13 + [W.LPCWSTR]
        self.font = gdi.CreateFontW(-18,0,0,0,400,0,0,0,1,0,0,0,0,"Yu Gothic UI")
        gui.SendMessage(self.panel, con.WM_SETFONT, self.font, 1)
        self.restart = gui.RegisterWindowMessage('TaskbarCreated')
        self.registered = []
        self.icon = gui.LoadIcon(0, con.IDI_INFORMATION)

    def tray(self):
        gui.Shell_NotifyIcon(gui.NIM_ADD, (self.hwnd, 0, gui.NIF_ICON | gui.NIF_MESSAGE | gui.NIF_TIP,
            TRAY, self.icon, 'Quorra 0.3 | Ctrl+Alt+F8 / F9 | 右クリックで終了'))

    def handle(self, hwnd, msg, wp, lp):
        if msg == HOTKEY:
            self.commands.put(wp)
        elif msg == TRAY and lp == con.WM_RBUTTONUP:
            menu = gui.CreatePopupMenu()
            try:
                gui.AppendMenu(menu, con.MF_STRING, 10, 'Quorra を終了')
                x,y = gui.GetCursorPos()
                gui.SetForegroundWindow(hwnd)
                gui.TrackPopupMenu(menu, con.TPM_RIGHTBUTTON, x,y,0,hwnd,None)
                gui.PostMessage(hwnd, con.WM_NULL, 0,0)
            finally:
                gui.DestroyMenu(menu)
        elif (msg == con.WM_COMMAND and (wp & 0xffff) == 10) or msg == con.WM_CLOSE:
            self.running = False
        elif msg == getattr(self,'restart',-1):
            self.tray()
        else:
            return gui.DefWindowProc(hwnd,msg,wp,lp)
        return 0

    def show(self, message, duration=0):
        self.hide_at = monotonic()+duration if duration else 0
        if not message:
            gui.ShowWindow(self.panel, con.SW_HIDE)
            return
        area = api.GetMonitorInfo(api.MonitorFromPoint(gui.GetCursorPos(), 2))['Work']
        left,top,right,bottom = area
        width = min(680, right-left-32)
        height = min(bottom-top-36, 108 + 29 * (len(message)//max(1,width//20)))
        gui.SetWindowText(self.panel, '  Quorra     /     VOICE   0.3\r\n\r\n  ' + message)
        gui.SetWindowPos(self.panel, con.HWND_TOPMOST, (left+right-width)//2, top+20,
                         width,height,con.SWP_NOACTIVATE | con.SWP_SHOWWINDOW)
        gui.InvalidateRect(self.panel, None, True)

    def abort(self, message):
        self.cancel.set()
        self.session.reset()
        self.show(message, 3)

    def command(self, code):
        s = self.session
        if code == 2:
            self.abort('取り消しました。')
        elif s.phase == Phase.IDLE:
            if self.worker and self.worker.is_alive():
                self.show('前の処理を終了しています。少し待ってください。', 2)
                return
            target = focus()
            if not target:
                self.show('入力欄を選択してください。', 3)
                return
            generation = s.start(target)
            self.cancel, self.done = Event(), Event()
            self.show('マイクを準備しています…')
            self.worker = Thread(target=record, args=(generation,self.done,self.cancel,self.messages),daemon=True)
            self.worker.start()
        elif s.phase == Phase.RECORDING:
            self.done.set()
            s.phase = Phase.PROCESSING
            self.show('日本語に変換しています…')
        elif s.phase == Phase.PREVIEW:
            s.confirm(monotonic())
            self.show('キーを離してください。')

    def tick(self):
        s = self.session
        now = monotonic()
        if self.hide_at and now >= self.hide_at:
            self.show('')
        if s.target and focus() != s.target:
            self.abort('入力先が変わったため取り消しました。')
        if s.expires and now >= s.expires:
            self.abort('時間切れのため取り消しました。')
        while not self.commands.empty():
            self.command(self.commands.get())
        try:
            generation, kind, value = self.messages.get_nowait()
        except Empty:
            pass
        else:
            if generation == s.generation:
                if kind == 'ready':
                    s.phase = Phase.RECORDING
                    self.show('● 録音中    最長30秒    Ctrl+Alt+F8 で停止    Ctrl+Alt+F9 で取消')
                elif kind == 'processing':
                    s.phase = Phase.PROCESSING
                    self.show('日本語に変換しています…')
                elif kind == 'error':
                    self.abort(value)
                elif kind == 'result':
                    if s.preview(generation,value,now):
                        self.show('Ctrl+Alt+F8 で入力    Ctrl+Alt+F9 で取消    45秒以内\r\n  '+s.text)
                    else:
                        self.show('認識結果が空か、300文字を超えました。', 3)
        if s.phase == Phase.RELEASING:
            target = s.target
            text = s.take(focus(),monotonic(),held())
            if text:
                self.show('')
                if not insert(text, target):
                    self.show('入力を完了できませんでした。入力欄を確認してください。', 4)

    def run(self):
        try:
            for code, vk in ((1,0x77),(2,0x78)):
                if not user.RegisterHotKey(self.hwnd,code,0x4003,vk):
                    raise RuntimeError('Ctrl+Alt+F8/F9 unavailable. Close other instance or conflicting app.')
                self.registered.append(code)
            self.tray()
            self.show('準備完了    入力欄を選び Ctrl+Alt+F8    終了はトレイを右クリック', 5)
            print('Quorra ready. Minimize this window. Ctrl+Alt+F8: start / stop / insert. Ctrl+Alt+F9: cancel. Ctrl+C: quit.',flush=True)
            while self.running and not gui.PumpWaitingMessages():
                if self.running:
                    self.tick()
                sleep(.025)
        except KeyboardInterrupt:
            pass
        finally:
            self.cancel.set()
            for code in self.registered:
                user.UnregisterHotKey(self.hwnd, code)
            try:
                gui.Shell_NotifyIcon(gui.NIM_DELETE, (self.hwnd,0))
            except gui.error:
                pass
            gui.DestroyWindow(self.panel)
            if self.font:
                gui.DeleteObject(self.font)
            gui.DestroyWindow(self.hwnd)

if __name__ == '__main__':
    if C.sizeof(Input) != 40:
        raise RuntimeError('Requires Windows x64 Python')
    Desktop().run()
