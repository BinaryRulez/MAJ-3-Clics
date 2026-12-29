import Foundation

/// Comparaison de versions « 1.2.10 », « 3.0b2 », « 142.0.1 (99) ».
enum Version {
    static func parts(_ s: String) -> [Int] {
        var out: [Int] = [], cur = ""
        for c in s.split(whereSeparator: { " (,+".contains($0) }).first ?? "" {
            if c.isASCII, c.isNumber { cur.append(c) }
            else if !cur.isEmpty { out.append(Int(cur) ?? 0); cur = "" }
        }
        if !cur.isEmpty { out.append(Int(cur) ?? 0) }
        return out
    }
    /// Vrai pour une bêta, une RC : comparaison numérique non fiable.
    static func isPrerelease(_ s: String) -> Bool {
        s.range(of: #"\d\s*[-._]?\s*(a|b|rc|alpha|beta|dev|pre|nightly)\d*"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// « 18.3.4-53630,x » devient « 18.3.4 » : la suite est un numéro de fabrication.
    static func visible(_ s: String) -> String {
        let v = s.split(separator: ",").first.map(String.init) ?? s
        if let i = v.firstIndex(of: "-"), v[..<i].contains(".") { return String(v[..<i]) }
        return v
    }
    /// « 491200 » et « 54.1.0 » ne se comparent pas.
    static func comparable(_ a: String, _ b: String) -> Bool {
        let x = parts(a), y = parts(b)
        return !x.isEmpty && !y.isEmpty && !((x.count == 1) != (y.count == 1) && max(x[0], y[0]) > 1000 && min(x[0], y[0]) < 1000)
    }
    static func compare(_ a: String, _ b: String) -> Int {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }
    static func newer(_ candidate: String, than installed: String) -> Bool {
        !parts(candidate).isEmpty && !parts(installed).isEmpty && compare(candidate, installed) > 0
    }
}
