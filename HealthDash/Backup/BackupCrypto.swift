import CommonCrypto
import CryptoKit
import Foundation

enum BackupError: LocalizedError, Equatable {
    case notABackup, newerVersion, wrongPassphrase, keyDerivation, noFolder, noKey, verifyFailed
    case otherBackupInFolder

    var errorDescription: String? {
        switch self {
        case .notABackup: "This isn't a Health Dash backup, or it's damaged."
        case .newerVersion: "This backup was made by a newer version of Health Dash."
        case .wrongPassphrase: "That passphrase didn't open the backup. If you're sure it's right, the file may be damaged."
        case .keyDerivation: "The encryption key couldn't be created."
        case .noFolder: "The backup folder can't be reached. Choose it again."
        case .noKey: "Backup needs your passphrase again on this iPhone. Set it up again in Settings."
        case .verifyFailed: "The backup was written but didn't read back correctly. Try again."
        case .otherBackupInFolder: "The folder holds a backup from another install, so it was left alone. Set backup up again to restore or keep it."
        }
    }
}

/// Readable without the passphrase. It holds no health data, and changing it breaks decryption.
struct BackupHeader: Codable, Equatable {
    var version = 1
    let installID: UUID
    let createdAt: Date
    let salt: Data
    let iterations: Int
}

struct BackupKey {
    let key: SymmetricKey
    let salt: Data
    let iterations: Int

    static let defaultIterations = 600_000

    /// PBKDF2-SHA256. Slow on purpose, to make guessing passphrases expensive.
    static func derive(_ passphrase: String, salt: Data? = nil, iterations: Int = defaultIterations) throws -> BackupKey {
        // A damaged file mustn't be able to hang the app or weaken the key to nothing.
        guard (1...5_000_000).contains(iterations) else { throw BackupError.notABackup }
        let salt = salt ?? SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let password = Array(passphrase.precomposedStringWithCanonicalMapping.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { s in
            password.withUnsafeBytes { p in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     p.bindMemory(to: CChar.self).baseAddress, password.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
            }
        }
        guard status == kCCSuccess else { throw BackupError.keyDerivation }
        return BackupKey(key: SymmetricKey(data: out), salt: salt, iterations: iterations)
    }
}

/// File layout: "HDBK", header length (4 bytes, big endian), header JSON, AES-256-GCM box.
enum BackupFile {
    private static let magic = Data("HDBK".utf8)

    static func seal(_ payload: Data, key: BackupKey, installID: UUID, date: Date = .now) throws -> Data {
        let header = try JSONEncoder().encode(BackupHeader(installID: installID, createdAt: date, salt: key.salt, iterations: key.iterations))
        var prefix = magic
        withUnsafeBytes(of: UInt32(header.count).bigEndian) { prefix.append(contentsOf: $0) }
        prefix.append(header)
        guard let box = try AES.GCM.seal(payload, using: key.key, authenticating: prefix).combined else { throw BackupError.keyDerivation }
        return prefix + box
    }

    static func header(of file: Data) throws -> BackupHeader { try split(file).header }

    static func open(_ file: Data, passphrase: String) throws -> Data {
        let header = try split(file).header
        return try open(file, key: .derive(passphrase, salt: header.salt, iterations: header.iterations))
    }

    static func open(_ file: Data, key: BackupKey) throws -> Data {
        let parts = try split(file)
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: parts.box), using: key.key, authenticating: parts.prefix)
        } catch { throw BackupError.wrongPassphrase }
    }

    private static func split(_ raw: Data) throws -> (header: BackupHeader, prefix: Data, box: Data) {
        let file = Data(raw)   // indices start at 0
        guard file.count > 8, file.prefix(4) == magic else { throw BackupError.notABackup }
        let length = file[4..<8].reduce(0) { $0 << 8 | Int($1) }
        guard length < 65_536, file.count > 8 + length else { throw BackupError.notABackup }
        let json = file[8..<(8 + length)]
        struct Version: Decodable { let version: Int }
        guard let v = try? JSONDecoder().decode(Version.self, from: json) else { throw BackupError.notABackup }
        guard v.version <= 1 else { throw BackupError.newerVersion }
        guard let header = try? JSONDecoder().decode(BackupHeader.self, from: json) else { throw BackupError.notABackup }
        return (header, file.prefix(8 + length), file.suffix(from: 8 + length))
    }
}
