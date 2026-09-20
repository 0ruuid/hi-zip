import Foundation

extension String.Encoding {
    static let gb18030 = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )
}

enum PathDecoder {
    static func decode(_ bytes: [UInt8]) -> String {
        if let s = String(bytes: bytes, encoding: .utf8) { return s }
        for encoding in [String.Encoding.gb18030, .shiftJIS, .windowsCP1252] {
            if let s = String(bytes: bytes, encoding: encoding) { return s }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
