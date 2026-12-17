// The key that proves a release came from Port's maker (Ed25519).
//   swift scripts/update-key.swift new            prints a new one: the secret half, then the public half
//   swift scripts/update-key.swift public         reads the secret half from standard input, prints the public half
//   swift scripts/update-key.swift sign <file>    reads the secret half from standard input, prints the file's signature
import CryptoKit
import Foundation

func secret() -> Curve25519.Signing.PrivateKey {
    let text = (readLine() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let data = Data(base64Encoded: text), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else {
        FileHandle.standardError.write(Data("That isn't a key.\n".utf8)); exit(1)
    }
    return key
}

switch CommandLine.arguments.dropFirst().first {
case "new":
    let key = Curve25519.Signing.PrivateKey()
    print(key.rawRepresentation.base64EncodedString()); print(key.publicKey.rawRepresentation.base64EncodedString())
case "public": print(secret().publicKey.rawRepresentation.base64EncodedString())
case "sign" where CommandLine.arguments.count == 3:
    let file = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]), options: .mappedIfSafe)
    print(try secret().signature(for: file).base64EncodedString())
default: print("usage: new | public | sign <file>"); exit(1)
}
