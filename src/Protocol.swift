import Foundation

/// Huawei SPP framing:
/// [0x5A][lenHi][lenLo][0x00][cmdHi][cmdLo][TLV...][crcHi][crcLo]
/// len = body.count (= number of parameter bytes + 3), CRC16-XMODEM over everything before CRC.
enum Hua {
    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for b in bytes {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc &<< 1) ^ 0x1021 : (crc &<< 1)
            }
        }
        return crc
    }

    static func encode(command: UInt16, tlvs: [(UInt8, [UInt8])] = []) -> [UInt8] {
        var body: [UInt8] = [0x00, UInt8(command >> 8), UInt8(command & 0xFF)]
        for (tag, value) in tlvs {
            body.append(tag)
            body.append(UInt8(value.count & 0xFF))
            body.append(contentsOf: value)
        }
        var frame: [UInt8] = [0x5A, UInt8((body.count >> 8) & 0xFF), UInt8(body.count & 0xFF)]
        frame.append(contentsOf: body)
        let crc = crc16(frame)
        frame.append(UInt8(crc >> 8))
        frame.append(UInt8(crc & 0xFF))
        return frame
    }

    struct Packet {
        let command: UInt16
        let tlvs: [UInt8: [UInt8]]

        var result: UInt8? { tlvs[0x7F].flatMap { $0.first } }
    }

    /// Extracts complete, CRC-valid packets from a stream buffer.
    static func drain(buffer: inout [UInt8]) -> [Packet] {
        var packets: [Packet] = []

        while true {
            // Drop noise before frame start.
            if let start = buffer.firstIndex(of: 0x5A), start > 0 {
                buffer.removeFirst(start)
            } else if buffer.first != 0x5A {
                if buffer.count > 8192 { buffer.removeAll() }
                break
            }

            guard buffer.count >= 5 else { break }
            let len = Int(buffer[1]) << 8 | Int(buffer[2])
            guard len >= 3 else {
                buffer.removeFirst()
                continue
            }
            let total = 3 + len + 2
            guard buffer.count >= total else { break }

            let packet = Array(buffer[0..<total])
            let bodyEnd = 3 + len
            let expected = UInt16(packet[bodyEnd]) << 8 | UInt16(packet[bodyEnd + 1])
            if crc16(Array(packet[0..<bodyEnd])) == expected, packet[3] == 0x00 {
                let command = UInt16(packet[4]) << 8 | UInt16(packet[5])
                let tlvs = parseTLVs(Array(packet[6..<bodyEnd]))
                packets.append(Packet(command: command, tlvs: tlvs))
            }
            buffer.removeFirst(total)
        }

        if buffer.count > 8192 { buffer.removeAll() }
        return packets
    }

    static func parseTLVs(_ bytes: [UInt8]) -> [UInt8: [UInt8]] {
        var result: [UInt8: [UInt8]] = [:]
        var i = 0
        while i + 1 < bytes.count {
            let tag = bytes[i]
            let n = Int(bytes[i + 1])
            guard i + 2 + n <= bytes.count else { break }
            result[tag] = Array(bytes[(i + 2)..<(i + 2 + n)])
            i += 2 + n
        }
        return result
    }
}

// MARK: - Commands

enum Cmd {
    static let deviceInfo: UInt16 = 0x0107
    static let battery: UInt16 = 0x0108
    static let batteryChanged: UInt16 = 0x0127
    static let inEar: UInt16 = 0x2B03
    static let inEarAlt: UInt16 = 0x2B25
    static let ancRead: UInt16 = 0x2B2A
    static let ancWrite: UInt16 = 0x2B04
    static let autoPauseRead: UInt16 = 0x2B11
    static let autoPauseWrite: UInt16 = 0x2B10
    static let longTapRead: UInt16 = 0x2B17
    static let longTapWrite: UInt16 = 0x2B16
    static let ancCycleRead: UInt16 = 0x2B19
    static let ancCycleWrite: UInt16 = 0x2B18
    static let swipeRead: UInt16 = 0x2B1F
    static let swipeWrite: UInt16 = 0x2B1E
    static let eqRead: UInt16 = 0x2B4A
    static let eqWrite: UInt16 = 0x2B49
    static let qualityRead: UInt16 = 0x2BA3
    static let qualityWrite: UInt16 = 0x2BA2
    static let dualRead: UInt16 = 0x2B2F
    static let dualWrite: UInt16 = 0x2B2E
    static let voiceRead: UInt16 = 0x0C02
    static let voiceWrite: UInt16 = 0x0C01
}
