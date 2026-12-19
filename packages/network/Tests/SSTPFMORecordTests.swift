import Foundation
import Testing
@testable import UtataneNetwork

@Test func `FMO encodes distinct ghosts and prevents record injection`() {
    let root = URL(fileURLWithPath: "/tmp/Utatane")
    let ghost = root.appending(path: "Ghosts/さくら")
    let record = SSTPFMORecord(
        ghostDirectory: ghost, basewareDirectory: root,
        name: "さくら\r\nforged.name\u{1}bad", partnerName: "うにゅう", fullName: "テスト",
        surfaces: [0: 7, 1: -1]
    )
    let second = SSTPFMORecord(
        ghostDirectory: root.appending(path: "Other/さくら"), basewareDirectory: root,
        name: "別のさくら", partnerName: "", fullName: "別", surfaces: [:]
    )
    let id = SSTPFMORecord.identifier(for: ghost)
    #expect(!SSTPFMORecord.matches(identifier: "", directory: ghost))
    #expect(!SSTPFMORecord.matches(identifier: "--other-flag", directory: ghost))
    #expect(SSTPFMORecord.matches(identifier: id.uppercased(), directory: ghost))
    #expect(!SSTPFMORecord.matches(identifier: id, directory: second.ghostDirectory))
    #expect(id.count == 32)
    #expect(id != SSTPFMORecord.identifier(for: second.ghostDirectory))
    let body = SSTPFMORecord.serialize([record, second])
    #expect(body.contains("\(id).sakura.surface\u{1}7\r\n"))
    #expect(body.contains("\(id).kero.surface\u{1}-1"))
    #expect(body.contains("\(id).name\u{1}さくらforged.namebad\r\n"))
    #expect(body.contains("\(id).ghostpath\u{1}\(ghost.path)/\r\n"))
    #expect(!body.contains(".hwnd"))
    let response = String(decoding: SSTPResponse(additionalData: body).data, as: UTF8.self)
    #expect(response.hasSuffix(body + "\r\n\r\n"))
    #expect(SSTPFMORecord.serialize([]).isEmpty)
}

@Test func `fmo publishes whole records with terminator space`() {
    func record(_ name: String) -> SSTPFMORecord {
        SSTPFMORecord(ghostDirectory: URL(fileURLWithPath: "/tmp/1"), basewareDirectory: URL(fileURLWithPath: "/tmp"),
                      name: name, partnerName: "", fullName: "例", surfaces: [:], shioriRunning: true)
    }
    let valid = record("あ")
    let body = SSTPFMORecord.serialize([valid])
    #expect(body.contains(".modulestate\u{1}shiori:running"))
    #expect(FMOPublisher.payload([record(String(repeating: "あ", count: 22000)), valid]) == Data((body + "\r\n").utf8))
    let unloaded = SSTPFMORecord(ghostDirectory: valid.ghostDirectory, basewareDirectory: valid.basewareDirectory, name: valid.name, partnerName: "", fullName: valid.fullName, surfaces: [:])
    let after = String(decoding: FMOPublisher.payload([unloaded]), as: UTF8.self)
    #expect(after.contains(".name\u{1}あ") && !after.contains("modulestate"))
    #expect(FMOPublisher.payload([]).isEmpty)
}
