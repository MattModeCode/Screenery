import Foundation
import Security

enum APIKey {
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrAccount as String: "OpenAI",
      kSecAttrService as String: "com.mattmodecode.Screenery",
    ]
  }
  struct Failure: LocalizedError {
    let status: OSStatus
    var errorDescription: String? {
      if status == errSecItemNotFound { return "Add your OpenAI API key in Settings first." }
      return SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
    }
  }
  static func read() throws -> String {
    var q = query
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    let code = SecItemCopyMatching(q as CFDictionary, &result)
    guard code == errSecSuccess, let bytes = result as? Data,
      let key = String(data: bytes, encoding: .utf8)
    else { throw Failure(status: code) }
    return key
  }
  static func save(_ new: String) throws {
    let key = new.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw Failure(status: errSecParam)
    }
    let value = [kSecValueData as String: Data(key.utf8)]
    var code = SecItemUpdate(query as CFDictionary, value as CFDictionary)
    if code == errSecItemNotFound {
      var item = query.merging(value) { $1 }
      item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      code = SecItemAdd(item as CFDictionary, nil)
    }
    guard code == errSecSuccess else { throw Failure(status: code) }
  }
  static func remove() throws {
    let code = SecItemDelete(query as CFDictionary)
    guard code == errSecSuccess || code == errSecItemNotFound else { throw Failure(status: code) }
  }
}
