"""Per-user options. Times are stored as integer seconds or minutes."""
import json
import os
import tempfile
from dataclasses import dataclass, asdict
from pathlib import Path

ICONS = {'quorra':'Q Voice', 'mic':'Mic', 'wave':'Wave'}

@dataclass(frozen=True)
class Settings:
    record_seconds: int = 30
    idle_minutes: int = 5
    preview_seconds: int = 45

    icon: str = 'quorra'

    def __post_init__(self):
        if self.icon not in ICONS:
            raise ValueError('Unknown icon')
        for value, low, high, label in (
            (self.record_seconds, 10, 600, '録音上限（秒）'),
            (self.idle_minutes, -1, 120, 'モデルの保持時間（分）'),
            (self.preview_seconds, 10, 600, '確認待ち（秒）')):
            if type(value) is not int or not low <= value <= high:
                raise ValueError(f'{label}は {low} ～ {high} の整数で指定してください。')

    @property
    def idle_label(self):
        return {-1:'終了まで保持', 0:'変換後すぐ解放'}.get(self.idle_minutes, f'{self.idle_minutes} 分後に解放')

    def due(self, last, now):
        return self.idle_minutes >= 0 and now - last >= self.idle_minutes * 60

def location():
    return Path(os.environ['LOCALAPPDATA']) / 'Quorra' / 'Desktop' / 'settings.json'

def load(path):
    try:
        return Settings(**json.loads(path.read_text(encoding='utf-8')))
    except (ValueError, TypeError, OSError):
        return Settings()

def save(path, config):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode='w', encoding='utf-8') as f:
        temp = Path(f.name)
        json.dump(asdict(config),f,indent=2)
    try:
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)

def dialog():
    import tkinter as tk
    from tkinter import ttk, messagebox
    win = tk.Tk()
    win.title('Quorra  |  設定')
    win.resizable(False,False)
    outer = ttk.Frame(win,padding=24)
    outer.pack()
    ttk.Label(outer,text='音声入力の設定',font=('Yu Gothic UI',16,'bold')).grid(row=0,column=0,columnspan=3,sticky='w',pady=(0,12))
    record,preview,idle,mode = [tk.StringVar() for _ in range(4)]
    modes = ('指定時間後に解放','変換後すぐ解放','終了まで保持')
    def row(i,label,var,low,high,unit):
        ttk.Label(outer,text=label).grid(row=i,column=0,sticky='w',padx=(0,25),pady=6)
        field=ttk.Spinbox(outer,textvariable=var,from_=low,to=high,width=8)
        field.grid(row=i,column=1,sticky='w')
        ttk.Label(outer,text=f'{unit}  ({low}～{high})').grid(row=i,column=2,sticky='w',padx=8)
        return field
    row(1,'最大録音時間（無音を含む）',record,10,600,'秒')
    row(2,'プレビューの表示時間',preview,10,600,'秒')
    ttk.Separator(outer).grid(row=3,column=0,columnspan=3,sticky='ew',pady=14)
    ttk.Label(outer,text='Whisper モデル').grid(row=4,column=0,sticky='w')
    select=ttk.Combobox(outer,values=modes,state='readonly',textvariable=mode,width=22)
    select.grid(row=4,column=1,columnspan=2,sticky='w')
    minutes=row(5,'最後の変換から解放まで',idle,1,120,'分')
    def toggle(*_):
        minutes.configure(state='normal' if mode.get()==modes[0] else 'disabled')
    select.bind('<<ComboboxSelected>>',toggle)
    icon = tk.StringVar()
    ttk.Separator(outer).grid(row=6,column=0,columnspan=3,sticky='ew',pady=10)
    ttk.Label(outer,text='タスクトレイのアイコン').grid(row=7,column=0,columnspan=3,sticky='w')
    choices=ttk.Frame(outer)
    choices.grid(row=8,column=0,columnspan=3,sticky='w',pady=10)
    for name,label in ICONS.items():
        button=ttk.Radiobutton(choices, text=label, value=name, variable=icon)
        try:
            button.preview=tk.PhotoImage(file=str(Path(__file__).parent/'icons'/(name+'.png')))
            button.configure(image=button.preview,compound='left')
        except tk.TclError:
            pass
        button.pack(side='left',padx=(0,24))
    def fill(cfg):
        icon.set(cfg.icon)
        record.set(str(cfg.record_seconds))
        preview.set(str(cfg.preview_seconds))
        idle.set(str(cfg.idle_minutes if cfg.idle_minutes>0 else 5))
        select.current({0:1,-1:2}.get(cfg.idle_minutes,0))
        toggle()
    fill(load(location()))
    ttk.Label(outer,text='解放後は次の変換時にモデルを読み直します。\nアイコンは保存後、すぐに切り替わります。',foreground='#48566a').grid(row=9,column=0,columnspan=3,sticky='w',pady=12)
    def apply():
        try:
            choice=select.current()
            delay=int(idle.get()) if choice==0 else (0 if choice==1 else -1)
            if choice==0 and not 1<=delay<=120:
                raise ValueError('解放までの時間は1～120分で指定してください。')
            save(location(), Settings(int(record.get()),delay,int(preview.get()),icon.get()))
        except (ValueError,OSError) as exc:
            messagebox.showerror('保存できません',str(exc),parent=win)
            return
        win.destroy()
    buttons=ttk.Frame(outer)
    buttons.grid(row=10,column=0,columnspan=3,sticky='ew',pady=(8,0))
    ttk.Button(buttons,text='初期値に戻す',command=lambda:fill(Settings())).pack(side='left')
    ttk.Button(buttons,text='保存',command=apply).pack(side='right')
    ttk.Button(buttons,text='キャンセル',command=win.destroy).pack(side='right',padx=8)
    win.bind('<Escape>',lambda e:win.destroy())
    win.lift()
    win.mainloop()

if __name__=='__main__':
    dialog()
