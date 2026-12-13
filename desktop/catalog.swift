import Foundation
enum ProtocolFamily {case v1,v2}
struct Entry:Encodable {let name:String;let ru:String;let mix:Mix}
@main struct Export {
    static func main() throws {
        let c=JSONEncoder();c.outputFormatting=[.sortedKeys]
        print(String(decoding:try c.encode(SoundMode.catalog.map{Entry(name:$0.name,ru:$0.hint,mix:$0.mix)}),as:UTF8.self))
    }
}
