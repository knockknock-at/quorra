import Foundation

enum DictationMarks {
    static let spoken = ["てん":"、","テン":"、","点":"、","読点":"、","まる":"。","マル":"。","丸":"。","句点":"。","改行":"\n","かいぎょう":"\n","はてな":"？","ハテナ":"？","疑問符":"？","びっくりマーク":"！","ビックリマーク":"！","感嘆符":"！"]
    static let hints = ["記号てん","記号まる","記号改行","記号はてな","記号びっくりマーク"]
    // Only match a bare command across explicit boundaries or a pause on both sides.
    static let matcher:NSRegularExpression = {
        let names = spoken.keys.sorted { $0.count > $1.count }.joined(separator:"|")
        let edge = "[\\s、。，．！？!?]"
        return try! NSRegularExpression(pattern:"(?:記号[ 　]*("+names+")|(?:^|(?<="+edge+"))("+names+")(?=$|"+edge+"))")
    }()
    struct Part {
        let range:NSRange
        let start:Double
        let duration:Double
    }
    static func render(_ input:String, parts:[Part] = [], commands:Bool, period:Bool) -> String {
        var value = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if commands {
            let original = input as NSString
            let padded = NSMutableString(string:input)
            var bound = original.length
            for i in parts.indices.reversed() {
                let p = parts[i]
                guard p.range.location >= 0, p.range.location <= bound, p.range.length <= bound - p.range.location,
                      p.duration > 0, spoken[original.substring(with:p.range)] != nil else { continue }
                if i > 0 && p.start - (parts[i-1].start + parts[i-1].duration) < 0.22 { continue }
                if i+1 < parts.count && parts[i+1].start - (p.start+p.duration) < 0.22 { continue }
                padded.insert(" ",at:NSMaxRange(p.range))
                padded.insert(" ",at:p.range.location)
                bound = p.range.location
            }
            let src = (padded as String).trimmingCharacters(in:.whitespacesAndNewlines) as NSString
            let matches = matcher.matches(in:src as String,range:NSRange(location:0,length:src.length))
            var output = ""
            var cursor = 0
            for m in matches {
                let key = src.substring(with:m.range(at:m.range(at:1).location == NSNotFound ? 2 : 1))
                guard let mark = spoken[key] else { continue }
                if m.range.location > cursor {
                    output += src.substring(with:NSRange(location:cursor,length:m.range.location-cursor))
                }
                while let last = output.last, " 　、，".contains(last) { output.removeLast() }
                if mark != "\n", let last = output.last, "。．".contains(last) { output.removeLast() }
                if mark == "\n" || output.last.map({String($0) != mark}) != false { output += mark }
                cursor = NSMaxRange(m.range)
                while cursor < src.length, [32,12288,12289,12290,65292,65294].contains(Int(src.character(at:cursor))) { cursor += 1 }
            }
            output += src.substring(from:cursor)
            value = output
        }
        if period, let last = value.last, !last.isWhitespace, !last.isPunctuation,
           !last.isSymbol, value.range(of:#"(?:https?://|www\.|\S+@)\S+$"#,options:.regularExpression) == nil {
            value += "。"
        }
        return value
    }
}
