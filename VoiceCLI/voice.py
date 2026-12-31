import sys, os, time, threading, queue, re, msvcrt, subprocess
from winpty import PtyProcess
import win32com.client
import pythoncom
if len(sys.argv)<2:
    print('Usage: voice codex | voice claude | voice cmd'); sys.exit(1)
cmd=subprocess.list2cmdline(sys.argv[1:]); p=PtyProcess.spawn(cmd, dimensions=(30,120))
q=queue.Queue(); lock=threading.Lock(); stop=threading.Event(); speaking=threading.Event(); buf=[]; last=[0]; ansi=re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07]*(?:\x07|\x1b\\)')
def send(s):
    with lock: p.write(s)
def reader():
    while not stop.is_set():
        try: s=p.read(4096)
        except (EOFError,OSError): break
        if not s: break
        print(s,end='',flush=True)
        with lock: buf.append(s); last[0]=time.monotonic()
    stop.set()
def speech():
    pythoncom.CoInitialize()
    try:
        v=win32com.client.Dispatch('SAPI.SpVoice')
        for t in v.GetVoices():
            if '411' in t.GetAttribute('Language').split(';'): v.Voice=t; break
        while not stop.is_set():
            try: s=q.get(timeout=.2)
            except queue.Empty: continue
            speaking.set()
            try: v.Speak(s)
            finally: speaking.clear()
    finally: pythoncom.CoUninitialize()
def listen():
    # Windows desktop speech recognition, push-to-talk via separate PowerShell process.
    speaking.wait(0) 
    if speaking.is_set(): print('\nWait until speech finishes.'); return
    script=os.path.join(os.path.dirname(__file__),'listen.ps1')
    r=subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',script],capture_output=True)
    s=r.stdout.decode('utf-8',errors='replace').strip()
    if r.returncode or not s: print('\nNo recognition: '+r.stderr.decode('utf-8',errors='replace')); return
    print('\nRecognized: '+s+'\nPress Enter to send, Esc to cancel.',flush=True)
    while True:
        k=msvcrt.getwch()
        if k=='\r': send(s+'\r'); return
        if k=='\x1b': return
threading.Thread(target=reader,daemon=True).start(); threading.Thread(target=speech,daemon=True).start()
print('\nVoiceCLI: F8 listen, F9 read recent output, F10 exit.\n',flush=True)
try:
    while not stop.is_set():
        if msvcrt.kbhit():
            k=msvcrt.getwch()
            if k in ('\x00','\xe0'):
                k=msvcrt.getwch()
                if k=='B': listen()
                elif k=='C':
                    with lock: s=ansi.sub('', ''.join(buf)); buf.clear()
                    s=re.sub(r'[\x00-\x08\x0b-\x1f]',' ',s).strip()
                    if s: q.put(s[-3000:])
                elif k=='D': break
                else:
                    keys={'H':'\x1b[A','P':'\x1b[B','K':'\x1b[D','M':'\x1b[C','S':'\x1b[3~'}
                    if k in keys: send(keys[k])
            else: send(k)
        time.sleep(.03)
finally:
    stop.set(); p.close()
