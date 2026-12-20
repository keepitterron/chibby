import Foundation
import Security

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name); if !ok { failures += 1 } }

// CRC: CRC-16/ARC check value, and the first entries of RoadSync's table (Checksum.java).
check(SABCrypto.crc16(Array("123456789".utf8)) == 0xBB3D, "crc16 ARC check value 0xBB3D")
check(SABCrypto.crc16([1]) == 49345, "crc16 table[1] = 49345 like RoadSync")
check(SABCrypto.crc16LE([3]) == [UInt8(SABCrypto.crc16([3]) & 0xFF), UInt8(SABCrypto.crc16([3]) >> 8)], "crc LE order")

// RSA exchange round trip: simulate the bike encrypting [pad|key|crc] to our modulus.
let priv = try SABCrypto.makeRSAKey()
let cmd = try SABCrypto.secureExchangeCommand(privateKey: priv)
check(cmd.count == 129 && cmd.first == 0x02, "exchange command = 0x02 + 128-byte modulus (\(cmd.count))")
let aesKey = (0..<16).map { _ in UInt8.random(in: 0...255) }
var block = [UInt8](repeating: 0, count: 110) + aesKey + SABCrypto.crc16LE(aesKey)
block[0] = 0; block[1] = 0x42
let cipher = SecKeyCreateEncryptedData(SecKeyCopyPublicKey(priv)!, .rsaEncryptionRaw, Data(block) as CFData, nil)! as Data
let recovered = try SABCrypto.aesKey(fromExchangeResponse: cipher, privateKey: priv)
check(recovered == Data(aesKey), "AES key recovered from RSA block")

// AES-ECB/PKCS7 against openssl, and a simulated validation answer.
let key = Data((0..<16).map { UInt8($0) })
let enc = try SABCrypto.aes(encrypt: true, key: key, data: Data([3, 1, 2]), padding: true)
print("AESHEX", enc.map { String(format: "%02x", $0) }.joined())
let vcmd = try SABCrypto.validationCommand(key: key)
check(vcmd.count == 18 && vcmd.prefix(2) == Data([1, 0]), "validation command = 01 00 + 16 bytes")
let answer = Data([0x01, 0x00]) + (try SABCrypto.aes(encrypt: true, key: key, data: Data([1, 0x2A, 0, 0, 0]), padding: true))
check(try SABCrypto.checkValidationResponse(answer, key: key) == 42, "validation answer parsed, increment 42")

exit(failures == 0 ? 0 : 1)
