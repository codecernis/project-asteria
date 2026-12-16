/// FNV-1a. The same number in every run, unlike `hashValue`, so a book keeps its generated cover colour.
public func stableHash(_ text: String) -> UInt64 {
    text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
}
