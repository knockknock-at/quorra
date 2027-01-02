import Foundation
@main struct Tests {
    static func main() {
        let cases = [
            ("今日は てん 晴れです まる","今日は、晴れです。"),
            ("今日は、てん、晴れです。まる。","今日は、晴れです。"),
            ("今日は記号てん晴れです記号まる","今日は、晴れです。"),
            ("一行目。 改行 二行目","一行目。\n二行目"),
            ("改行","\n"), ("まる","。"),("てん","、"),
            ("明日 はてな","明日？"),("すごい びっくりマーク","すごい！"),
            ("まるで満点の天気。困ることもある","まるで満点の天気。困ることもある"),
            ("集まる予定です","集まる予定です"),("改行方法を教えて","改行方法を教えて"),
            ("今日は晴れです。","今日は晴れです。"),("","")]
        for (a,b) in cases { precondition(DictationMarks.render(a,commands:true,period:false) == b, a) }
        let parts = [DictationMarks.Part(range:NSRange(location:0,length:2),start:0,duration:0.5),
                     DictationMarks.Part(range:NSRange(location:2,length:2),start:1,duration:0.4)]
        precondition(DictationMarks.render("確認まる",parts:parts,commands:true,period:false) == "確認。")
        for a in ["","そうです。","明日？","はい！","https://example.com/a","a@b.co","あ、"] {
            precondition(DictationMarks.render(a,commands:false,period:true) == a)
        }
        precondition(DictationMarks.render("テスト",commands:true,period:true) == "テスト。")
        precondition(DictationMarks.render("てん まる",commands:false,period:false) == "てん まる")
        print("DictationMarks tests passed")
    }
}
