import CryptoKit
import Foundation
import Security

/// The public certificate authorities INFO's host uses. A chain ending anywhere else, such as a proxy's own
/// certificate installed on the phone, can still show INFO's pages but can't vouch for who signed in.
/// If INFO moves to a new authority, only the automatic dining setup stops working.
enum PublicRoots {
  private static let sha256: Set<String> = [
    "96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6",  // ISRG Root X1
    "34d8a73ee208d9bcdb0d956520934b4e40e69482596e8b6f73c8426b010a6f48",  // GTS Root R3
    "cbb522d7b7f127ad6a0113865bdf1cd4102e7d0759af635a7cf4720dc963c53b",  // GlobalSign
    "e793c9b02fd8aa13e21c31228accb08119643b749c898964b1746d46c3d4cbd2",  // USERTrust RSA Certification Authority
    "3417bb06cc6007da1b961c920b8ab4ce3fad820e4aa30b9acbc4a74ebdcebc65",  // SSL.com Root Certification Authority ECC
    "4ff460d54b9c86dabfbcfc5712e0400d2bed3fbc4d4fbdaa86e06adcd2a9ad7a",  // USERTrust ECC Certification Authority
    "ebd41040e4bb3ec742c9e381d31ef2a41a48b6685c96e7cef3c1df6cd4331c99",  // GlobalSign Root CA
    "31ad6648f8104138c738f39ea4320133393e3a18cc02296ef97c2ac9ef6731d0",  // DigiCert Global Root G3
    "69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470",  // ISRG Root X2
    "cb3ccbb76031e5e0138f8dd39a23f9de47ffc35e43c1144cea27d46a5ab1cb5f",  // DigiCert Global Root G2
    "85666a562ee0be5ce925c1d8890a6f76a87ec16d4d7d5f29ea7419cf20123b69",  // SSL.com Root Certification Authority RSA
    "2cabeafe37d06ca22aba7391c0033d25982952c453647349763a3ab5ad6ccf69",  // GlobalSign
    "8d25cd97229dbf70356bda4eb3cc734031e24cf00fafcfd32dc76eb5841c7ea8",  // GTS Root R2
    "c90f26f0fb1b4018b22227519b5ca2b53e2ca5b3be5cf18efe1bef47380c5383",  // Sectigo Public Server Authentication Root E46
    "179fbc148a3dd00fd24ea13458cc43bfa7f59c8182d783a513f6ebec100c8924",  // GlobalSign
    "8faf7d2e2cb4709bb8e0b33666bf75a5dd45b5de480f8ea8d4bfe6bebc17f2ed",  // SSL.com TLS RSA Root CA 2022
    "d947432abde7b7fa90fc2e6b59101b1280e0e1c7e4e40fa3c6887fff57a7f4cf",  // GTS Root R1
    "7bb647a62aeeac88bf257aa522d01ffea395e0ab45c73f93f65654ec38f25a06",  // Sectigo Public Server Authentication Root R46
    "349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d",  // GTS Root R4
    "4348a0e9444c78cb265e058d5e8944b4d84f9662bd26db257f8934a443c70161",  // DigiCert Global Root CA
    "b085d70b964f191a73e4af0d54ae7a0e07aafdaf9b71dd0862138ab7325a24a2",  // GlobalSign
    "c32ffd9f46f936d16c3673990959434b9ad60aafbb9e7cf33654f144cc1ba143",  // SSL.com TLS ECC Root CA 2022
  ]

  static func vouch(for trust: SecTrust?) async -> Bool {
    guard let trust else { return false }
    guard SecTrustEvaluateWithError(trust, nil), let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let root = chain.last else { return false }
    let digest = SHA256.hash(data: SecCertificateCopyData(root) as Data).map { String(format: "%02x", $0) }.joined()
    return sha256.contains(digest)
  }
}
