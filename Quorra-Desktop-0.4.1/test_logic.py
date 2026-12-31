import unittest
from logic import Session, Phase, events

class Dictation(unittest.TestCase):
    def setUp(self):
        self.s=Session()
        self.focus=(11,22)
        self.g=self.s.start(self.focus)
        self.s.phase=Phase.PROCESSING

    def preview(self):
        self.assertTrue(self.s.preview(self.g,'  明日、駅で。 ',0))

    def test_confirmation_and_release(self):
        self.preview()
        self.assertEqual(self.s.take(self.focus,1,False),'')
        self.s.confirm(2)
        self.assertEqual(self.s.take(self.focus,2,True),'')
        self.assertEqual(self.s.take(self.focus,3,False),'明日、駅で。')
        self.assertEqual(self.s.take(self.focus,3,False),'')

    def test_target_change(self):
        self.preview()
        self.s.confirm(2)
        self.assertEqual(self.s.take((11,23),3,False),'')
        self.assertEqual(self.s.phase,Phase.IDLE)

    def test_late_result_after_cancel(self):
        self.s.reset()
        self.s.start(self.focus)
        self.s.phase=Phase.PROCESSING
        self.assertFalse(self.s.preview(self.g,'遅延',1))

    def test_expiry(self):
        self.preview()
        self.s.confirm(46)
        self.assertEqual(self.s.take(self.focus,46,False),'')

    def test_stuck_modifier(self):
        self.preview()
        self.s.confirm(1)
        self.assertEqual(self.s.take(self.focus,4,False),'')

    def test_empty(self):
        self.assertFalse(self.s.preview(self.g,'  ',0))

    def test_long(self):
        self.assertFalse(self.s.preview(self.g,'あ'*12001,0))

    def test_no_controls_and_surrogates(self):
        self.assertEqual(list(events('あ\r\n\t\x1b😀')),[(0x3042,4),(0x3042,6),
                          (0xd83d,4),(0xd83d,6),(0xde00,4),(0xde00,6)])

if __name__=='__main__':
    unittest.main()
