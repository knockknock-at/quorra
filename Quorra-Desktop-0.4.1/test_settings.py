import tempfile
import unittest
from pathlib import Path
from preferences import Settings,load,save
from logic import Session,Phase

class Options(unittest.TestCase):
    def test_roundtrip(self):
        with tempfile.TemporaryDirectory() as root:
            p=Path(root)/'nested'/'settings.json'
            self.assertEqual(load(p),Settings())
            for cfg in (Settings(10,0,10),Settings(600,-1,600),Settings(180,120,90)):
                save(p,cfg)
                self.assertEqual(load(p),cfg)
            for broken in ('{','null','{"record_seconds":false}','{"idle_minutes":-2}'):
                p.write_text(broken)
                self.assertEqual(load(p),Settings())

    def test_invalid_ranges(self):
        for args in ((9,5,45),(601,5,45),(30,-2,45),(30,121,45),(30,0,9),(30,0,601)):
            with self.assertRaises(ValueError):
                Settings(*args)

    def test_idle_policy(self):
        self.assertFalse(Settings().due(10,309.9))
        self.assertTrue(Settings().due(10,310))
        self.assertFalse(Settings(idle_minutes=-1).due(0,99999))
        self.assertTrue(Settings(idle_minutes=0).due(7,7))

    def test_long_preview(self):
        s=Session()
        token=s.start((1,2))
        s.phase=Phase.PROCESSING
        self.assertTrue(s.preview(token,'あ'*12000,3,120))
        self.assertEqual(s.expires,123)

    def test_migration_and_icon_choice(self):
        with tempfile.TemporaryDirectory() as root:
            path=Path(root)/'settings.json'
            path.write_text('{"record_seconds":180,"idle_minutes":0,"preview_seconds":80}')
            cfg=load(path)
            self.assertEqual(cfg,Settings(180,0,80,'quorra'))
            for name in ('mic','wave','quorra'):
                save(path,Settings(180,0,80,name))
                self.assertEqual(load(path),Settings(180,0,80,name))
            with self.assertRaises(ValueError):
                Settings(icon='../other')

    def test_icons(self):
        import struct
        from preferences import ICONS
        folder=Path(__file__).parent/'icons'
        for name in ICONS:
            data=(folder/(name+'.ico')).read_bytes()
            self.assertEqual(struct.unpack_from('<HHH',data),(0,1,7))
            self.assertEqual(sorted(data[6+16*i] for i in range(7)),[16,20,24,32,40,48,64])
            self.assertEqual((folder/(name+'.png')).read_bytes()[1:4],b'PNG')
