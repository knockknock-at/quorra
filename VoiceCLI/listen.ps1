$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
try {
 Add-Type -AssemblyName System.Speech
 $culture = [System.Globalization.CultureInfo]::GetCultureInfo('ja-JP')
 $engine = [System.Speech.Recognition.SpeechRecognitionEngine]::new($culture)
 $engine.LoadGrammar([System.Speech.Recognition.DictationGrammar]::new())
 $engine.SetInputToDefaultAudioDevice()
 $result = $engine.Recognize([TimeSpan]::FromSeconds(15))
 if ($result) { [Console]::WriteLine($result.Text) }
 $engine.Dispose()
} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }
