# Quorra | 声で使うAIアシスタント

Windows の端末で、話した内容を確認してから送り、出力を音声で聞くための試作です。

## [Quorra Desktop v0.4.1 試験版](Quorra-Desktop-0.4.1/)

![Q Voice](Quorra-Desktop-0.4.1/icons/quorra.png) ![Mic](Quorra-Desktop-0.4.1/icons/mic.png) ![Wave](Quorra-Desktop-0.4.1/icons/wave.png)

旧版を終了し、`Quorra-Desktop-0.4.1/start.cmd` を実行します。トレイの「設定…」でアイコンを選べます。時間設定は引き継ぎます。Windows 実機での切り替えは未検証です。

## [Quorra Desktop v0.4 試験版](Quorra-Desktop-0.4/)

旧版を終了し、`Quorra-Desktop-0.4/start.cmd` を実行します。通知領域の Quorra アイコンから「設定…」「モデルを今すぐ解放」「Quorra を終了」を選べます。録音上限（10～600秒）、プレビュー時間、モデルの保持時間を保存できます。Windows 実機未検証です。[設定と使い方](Quorra-Desktop-0.4/README.md)

## [Quorra Desktop v0.3 試験版](Quorra-Desktop-0.3/)

Windows の他のアプリへ音声で入力する試験版です。展開後に `Quorra-Desktop-0.3/start.cmd` を実行し、メモ帳でお試しください。Ctrl + Alt + F8 で録音開始、再度押して停止、プレビューを確認してもう一度押すと文章を入力します。Ctrl + Alt + F9 で取消。Enter は送信しません。Windows での実動作は未検証です。[制約とテスト手順](Quorra-Desktop-0.3/README.md)

## [VoiceCLI v0.2.1 試験版](Quorra-VoiceCLI-0.2.1/)

v0.2.1 は仮想環境とモデルを `%LOCALAPPDATA%\Quorra\VoiceCLI-021` に保存します。起動時に pip の読み込みを確認し、失敗した場合は別の仮想環境を作ります。[旧版 v0.2](Quorra-VoiceCLI-0.2/) の `.venv` は削除不要です。

Windows x64、Python 3.11 / 3.12 と py ランチャー、マイクが必要です。Windows 実機での動作・認識精度は未検証です。

1. ZIP を展開し、Quorra-VoiceCLI-0.2.1 内の `test.cmd` を実行します。初回は依存ライブラリと多言語 small モデルをダウンロードします。認識は CPU でローカル実行します。
2. F8 を押し、REC 表示後に話して、もう一度 F8 を押します。テストでは結果を表示するだけです。待機中の F10 で終了します。
3. `compare.cmd` では base も取得し、同じ音声の認識結果と処理時間を比較できます。
4. 端末に送信する場合は同フォルダーで `.\voice.cmd cmd` または `.\voice.cmd powershell.exe` を起動します。認識後の Enter は実行、Esc は取消です。機密情報や危険なコマンドには使用しないでください。

送信先は VoiceCLI から起動した端末プログラムに限ります。別ウィンドウやブラウザなどへの直接入力は未対応です。旧版の PATH 設定は変更しません。[詳細手順](Quorra-VoiceCLI-0.2.1/README.txt)

![Quorraの機能と製品の関係図](docs/quorra-map.svg)

## VoiceCLI v0.1（実験版）

Windows 10/11、Python 3.11 または 3.12 と py ランチャー、日本語デスクトップ音声認識（SAPI）、マイクが必要です。Windows 実機では未検証です。

1. VoiceCLI フォルダーの install.cmd を確認して実行します。ネット接続が必要です。ユーザーの PATH にインストール先を追加します。
2. 新しい端末で `voice cmd` を起動します。まずキーボードで `echo hello` を実行し、F9 で出力を確認します。
3. F8 で一度話し、表示された文を Esc で破棄できることを確認します。Enter は端末に送信して実行するため、コマンドとして安全な内容だけを送ってください。F10 で終了します。
4. 削除時は終了後、展開元の uninstall.cmd を実行します。%LOCALAPPDATA% 配下の VoiceCLI フォルダー全体を削除します。

F9 は前回からの端末出力の末尾最大3,000文字を読みます。入力や秘密情報も読み上げる可能性があります。機密情報を扱う端末では使わないでください。全画面表示や一部の CLI 起動方法は未検証です。

[プロダクト設計と検証項目](docs/design.md)
