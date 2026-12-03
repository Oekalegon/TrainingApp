import CryptoKit
import Foundation

/// The code that pairs an iPhone with a Mac (MAC-102, `docs/design/mac-app.md`): shown by the Mac,
/// typed once on the iPhone, and the source of the key that encrypts every connection between them.
///
/// Twelve characters of Crockford's base 32, 60 bits: someone recording the traffic can't try them all,
/// as they could a six-digit code.
struct LinkPairingCode: Equatable, Sendable {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let length = 12
    /// How often the code is hashed into the key, so that each guess costs something.
    private static let rounds = 100_000

    /// The twelve characters, without separators.
    let value: String

    /// A new random code.
    static func generate() -> LinkPairingCode {
        var random = SystemRandomNumberGenerator()
        return LinkPairingCode(value: String((0..<length).map { _ in alphabet.randomElement(using: &random)! }))
    }

    private init(value: String) {
        self.value = value
    }

    /// Reads a code as typed: any case, with or without spaces and dashes, and with the letters O, I
    /// and L, which the alphabet leaves out, read as the digits they look like.
    init?(typed: String) {
        let characters = typed.uppercased().compactMap { character -> Character? in
            switch character {
            case " ", "-", "–": nil
            case "O": "0"
            case "I", "L": "1"
            default: character
            }
        }
        guard characters.count == Self.length, characters.allSatisfy(Self.alphabet.contains) else { return nil }
        value = String(characters)
    }

    /// "ABCD-EFGH-JKMN".
    var formatted: String {
        stride(from: 0, to: value.count, by: 4)
            .map { String(Array(value)[$0..<min($0 + 4, value.count)]) }
            .joined(separator: "-")
    }

    /// The pre-shared key both ends derive from the code. Takes a moment on purpose; call it off the
    /// main actor.
    func key() -> Data {
        let salt = Data("org.oekalegon.trainingapp.link.v1".utf8)
        let code = Data(value.utf8)
        var digest = Data(SHA256.hash(data: salt + code))
        for _ in 1..<Self.rounds {
            digest = Data(SHA256.hash(data: digest + salt + code))
        }
        return digest
    }
}
