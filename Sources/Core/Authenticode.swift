import CryptoKit
import Foundation
import Security

/// 윈도우 실행 파일에 든 서명(Authenticode)을 확인한다. 맥의 codesign은 이 서명을 읽지 못해 직접 읽고, 인증서가 믿을 만한지는 맥에 맡긴다.
///
/// 회사의 인증서는 몇 해마다 끝나지만 그전에 서명한 파일은 계속 쓰인다(스팀 설치 파일이 그렇다). 그래서 오늘이 아니라 인증서가 살아 있던 때를 기준으로 본다.
/// 서명한 시각의 도장과 인증서 취소는 보지 않는다.
enum Authenticode {
    /// 파일이 서명된 뒤 바뀌지 않았고, 서명한 회사의 이름이 이 가운데 있는지
    static func isSigned(_ file: Data, by companies: Set<String>) -> Bool {
        guard let signer = signer(of: file) else { return false }
        return companies.contains(signer)
    }

    /// 서명한 회사의 이름. 서명이 없거나 파일이 바뀌었거나 믿을 수 없으면 nil
    static func signer(of file: Data) -> String? {
        let file = Data(file) // 첫 자리를 0으로 맞춘다.
        guard let image = image(file),
              // 서명: ContentInfo { signedData, [0] { SignedData { 판, 방식, 내용, [0] 인증서들, 서명한 사람들 } } }
              let outer = DER(image.signature)?.children, outer.count > 1, outer[0].is(oid: signedData),
              let signed = outer[1].children?.first?.children, signed.count > 4,
              let content = signed[2].children, content.count > 1, content[0].is(oid: indirectData),
              let indirect = content[1].children?.first, let parts = indirect.children, parts.count > 1,
              let digest = parts[1].children, digest.count > 1, let hash = digest[0].children?.first.flatMap(Hash.init),
              // 1. 서명에 적힌 값이 이 파일의 값인지
              digest[1].body == hash.digest(image.covered),
              let signers = signed.last?.children, signers.count == 1, let info = signers[0].children, info.count > 5,
              let serial = info[1].children?.last?.body, let used = info[2].children?.first.flatMap(Hash.init), info[3].tag == 0xA0, info[5].tag == 0x04,
              // 2. 그 값이 서명한 내용에 들어 있는지
              let notes = info[3].children, value(contentType, in: notes)?.is(oid: indirectData) == true,
              value(messageDigest, in: notes)?.body == used.digest(indirect.body),
              // 3. 서명이 인증서의 열쇠로 한 것인지
              let certificates = signed.first(where: { $0.tag == 0xA0 })?.children?.compactMap({ SecCertificateCreateWithData(nil, $0.raw as CFData) }),
              let mine = certificates.first(where: { SecCertificateCopySerialNumberData($0, nil) as Data? == serial }), let key = SecCertificateCopyKey(mine),
              SecKeyVerifySignature(key, used.algorithm, (Data([0x31]) + info[3].raw.dropFirst()) as CFData, info[5].body as CFData, nil)
        else { return nil }
        return company(of: mine, among: certificates)
    }

    // MARK: 실행 파일

    /// 서명이 덮는 부분(검사 값과 서명 자리를 뺀 모두)과 서명
    private static func image(_ file: Data) -> (covered: [Data], signature: Data)? {
        func number(_ at: Int, _ size: Int) -> Int? { at >= 0 && at + size <= file.count ? (0..<size).reduce(0) { $0 | Int(file[at + $1]) << (8 * $1) } : nil }
        guard file.starts(with: Data("MZ".utf8)), let pe = number(60, 4), number(pe, 4) == 0x4550, let magic = number(pe + 24, 2), [0x10B, 0x20B].contains(magic) else { return nil }
        let sum = pe + 24 + 64, entry = pe + 24 + (magic == 0x10B ? 96 : 112) + 32
        // 서명은 파일의 맨 끝에 있어야 한다. 그 뒤에 무엇을 붙였으면 믿지 않는다.
        guard let at = number(entry, 4), let size = number(entry + 4, 4), at >= entry + 8, size > 8, at + size == file.count,
              let length = number(at, 4), length > 8, length <= size, number(at + 6, 2) == 2 else { return nil }
        return ([file[0..<sum], file[(sum + 4)..<entry], file[(entry + 8)..<at]], file[(at + 8)..<(at + length)])
    }

    // MARK: 인증서

    private static func company(of mine: SecCertificate, among all: [SecCertificate]) -> String? {
        let keys = [kSecOIDX509V1SubjectName, kSecOIDX509V1ValidityNotAfter, kSecOIDExtendedKeyUsage] as CFArray
        guard let values = SecCertificateCopyValues(mine, keys, nil) as? [String: [String: Any]] else { return nil }
        func value(_ key: CFString) -> Any? { values[key as String]?[kSecPropertyKeyValue as String] }
        // 프로그램에 서명하라고 준 인증서인지
        guard let uses = value(kSecOIDExtendedKeyUsage) as? [Data], uses.contains(codeSigning), let end = value(kSecOIDX509V1ValidityNotAfter) as? Double else { return nil }
        var trust: SecTrust?
        guard SecTrustCreateWithCertificates([mine] + all.filter { $0 != mine } as CFArray, SecPolicyCreateBasicX509(), &trust) == errSecSuccess, let trust else { return nil }
        SecTrustSetNetworkFetchAllowed(trust, false)
        SecTrustSetVerifyDate(trust, min(Date(), Date(timeIntervalSinceReferenceDate: end - 1)) as CFDate)
        guard SecTrustEvaluateWithError(trust, nil), let names = value(kSecOIDX509V1SubjectName) as? [[String: Any]] else { return nil }
        return names.first { $0[kSecPropertyKeyLabel as String] as? String == kSecOIDOrganizationName as String }?[kSecPropertyKeyValue as String] as? String
    }

    // MARK: 서명의 형식

    private static let signedData: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02]
    private static let indirectData: [UInt8] = [0x2B, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x01, 0x04]
    private static let contentType: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x03]
    private static let messageDigest: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x09, 0x04]
    private static let codeSigning = Data([0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x03])

    private static func value(_ oid: [UInt8], in notes: [DER]) -> DER? {
        notes.lazy.compactMap(\.children).first { $0.count > 1 && $0[0].is(oid: oid) }?[1].children?.first
    }

    private enum Hash {
        case sha256, sha384, sha512

        /// 약한 것으로 밝혀진 SHA-1과 MD5는 받지 않는다.
        init?(_ oid: DER) {
            let sha2: [UInt8] = [0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02]
            if oid.is(oid: sha2 + [1]) { self = .sha256 } else if oid.is(oid: sha2 + [2]) { self = .sha384 } else if oid.is(oid: sha2 + [3]) { self = .sha512 } else { return nil }
        }

        var algorithm: SecKeyAlgorithm {
            switch self { case .sha256: .rsaSignatureMessagePKCS1v15SHA256; case .sha384: .rsaSignatureMessagePKCS1v15SHA384; case .sha512: .rsaSignatureMessagePKCS1v15SHA512 }
        }

        func digest(_ parts: [Data]) -> Data {
            func run<H: HashFunction>(_ hash: H) -> Data { var hash = hash; parts.forEach { hash.update(data: $0) }; return Data(hash.finalize()) }
            return switch self { case .sha256: run(SHA256()); case .sha384: run(SHA384()); case .sha512: run(SHA512()) }
        }
        func digest(_ part: Data) -> Data { digest([part]) }
    }

    /// 인증서와 서명을 적는 형식의 한 덩이
    private struct DER {
        let tag: UInt8, raw: Data, body: Data

        init?(_ data: Data) {
            guard let tag = data.first, data.count > 1 else { return nil }
            var at = data.startIndex + 1, length = Int(data[at])
            at += 1
            if length > 127 {
                let count = length & 127
                guard (1...4).contains(count), data.endIndex - at >= count else { return nil }
                length = data[at..<(at + count)].reduce(0) { $0 << 8 | Int($1) }
                at += count
            }
            guard data.endIndex - at >= length else { return nil }
            (self.tag, raw, body) = (tag, data[data.startIndex..<(at + length)], data[at..<(at + length)])
        }

        var children: [DER]? {
            guard tag & 0x20 != 0 else { return nil }
            var rest = body, found: [DER] = []
            while !rest.isEmpty {
                guard let next = DER(rest) else { return nil }
                found.append(next)
                rest = rest.dropFirst(next.raw.count)
            }
            return found
        }

        func `is`(oid: [UInt8]) -> Bool { tag == 6 && body.elementsEqual(oid) }
    }
}
