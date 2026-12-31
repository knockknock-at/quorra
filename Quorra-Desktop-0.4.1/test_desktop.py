import os,sys,ctypes,unittest
from queue import Queue
from threading import Event
from types import SimpleNamespace
from unittest.mock import MagicMock,patch
from preferences import Settings
from logic import Session,Phase

class DesktopTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import importlib.util
        from pathlib import Path
        spec=importlib.util.spec_from_file_location('desktop_mock',Path(__file__).with_name('desktop.py'))
        cls.app=importlib.util.module_from_spec(spec)
        with patch.dict(os.environ,LOCALAPPDATA='.'), patch.object(ctypes,'WinDLL',create=True), patch.dict(sys.modules,{k:MagicMock() for k in ('win32api','win32gui','win32con')}):
            spec.loader.exec_module(cls.app)

    def setUp(self):
        a=self.app
        d=self.d=a.Desktop.__new__(a.Desktop)
        d.options=Settings(300,5,90)
        d.worker=d.settings_window=None
        d.last_use=d.hide_at=0
        d.messages,d.commands=Queue(),Queue()
        d.pages=[]
        d.show=MagicMock()
        d.cancel=Event()
        d.session=Session()
        a.focus=lambda:(1,2)
        a.monotonic=lambda:100
        a.held=lambda:False
        a.insert=MagicMock(return_value=True)
        a.model=MagicMock()
        a.model.cache_info.return_value.currsize=1

    def test_page_confirmation(self):
        s=self.d.session
        s.start((1,2))
        s.phase=Phase.PROCESSING
        self.d.messages.put((s.generation,'result','あ'*490))
        self.d.tick()
        self.assertEqual(s.expires,190)
        for i in (1,2):
            self.d.commands.put(1)
            self.d.tick()
            self.assertEqual(self.d.page,i)
            self.app.insert.assert_not_called()
        self.d.commands.put(1)
        self.d.tick()
        self.app.insert.assert_called_once_with('あ'*490,(1,2))

    def test_release_waits_for_worker(self):
        self.d.worker=SimpleNamespace(is_alive=lambda:True)
        self.d.options=Settings(idle_minutes=0)
        self.d.tick()
        self.app.model.cache_clear.assert_not_called()
        self.d.worker=None
        self.d.tick()
        self.app.model.cache_clear.assert_called_once()

    def test_audio_limit(self):
        import numpy as np
        sd=MagicMock()
        stream=sd.InputStream.return_value.__enter__.return_value
        stream.read.return_value=(np.zeros((800,1)),False)
        with patch.dict(sys.modules,sounddevice=sd):
            self.app.record(1,Event(),Event(),self.d.messages,60)
        self.assertEqual(stream.read.call_count,1200)
        self.assertIn((1,'elapsed',60),list(self.d.messages.queue))

    def test_icon_refresh(self):
        d=self.d
        d.icon, d.owns_icon, d.hwnd=10, False, 42
        d.load_icon=MagicMock(side_effect=[(11,True),(12,True),(13,False)])
        with patch.object(self.app,'gui') as g:
            d.refresh_icon('mic')
            self.assertEqual(d.icon,11)
            g.DestroyIcon.assert_not_called()
            d.refresh_icon('wave')
            g.DestroyIcon.assert_called_once_with(11)
            d.refresh_icon('quorra')
            self.assertEqual(d.icon,12)
            self.assertEqual(g.Shell_NotifyIcon.call_count,2)
