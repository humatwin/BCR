import Foundation

/// Trajectoire du volant conservée sur l'appareil avec chaque rapport, pour revoir
/// le match avec le suivi après avoir rouvert la vidéo d'origine. Seules les positions
/// normalisées dans l'image sont gardées : aucune image ni vidéo.
/// Un fichier par rapport, hors de l'archive JSON, pour ne pas alourdir son écriture.
enum AnalystTrack {
    /// Trois Float32 par point : temps, x et y, en petit-boutiste.
    private static let stride = 12

    static func encode(_ dots: [ShuttleDot]) -> Data {
        var data = Data(capacity: dots.count * stride)
        for dot in dots {
            for value in [Float(dot.time), Float(dot.image.x), Float(dot.image.y)] {
                withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    /// Ignore un fichier tronqué ou des valeurs invalides plutôt que d'afficher un tracé faux.
    static func decode(_ data: Data) -> [ShuttleDot] {
        guard data.count % stride == 0 else { return [] }
        var dots = [ShuttleDot]()
        dots.reserveCapacity(data.count / stride)
        data.withUnsafeBytes { raw in
            func value(_ offset: Int) -> Float {
                Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
            }
            var last = -Double.infinity
            for start in Swift.stride(from: 0, to: raw.count, by: stride) {
                let t = Double(value(start)), x = Double(value(start + 4)), y = Double(value(start + 8))
                guard t.isFinite, t >= last, (0...1).contains(x), (0...1).contains(y) else { continue }
                dots.append(ShuttleDot(time: t, image: FloorPoint(x, y), confidence: 1))
                last = t
            }
        }
        return dots
    }

    static func directory(subject: UUID) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return base.appendingPathComponent("analyst-tracks-\(subject)", isDirectory: true)
    }

    private static func file(report: UUID, subject: UUID) throws -> URL {
        try directory(subject: subject).appendingPathComponent("\(report).track")
    }

    static func save(_ dots: [ShuttleDot], report: UUID, subject: UUID) throws {
        guard !dots.isEmpty else { return }
        let folder = try directory(subject: subject)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encode(dots).write(to: file(report: report, subject: subject),
                               options: [.atomic, .completeFileProtection])
    }

    static func load(report: UUID, subject: UUID) -> [ShuttleDot] {
        guard let url = try? file(report: report, subject: subject),
              let data = try? Data(contentsOf: url) else { return [] }
        return decode(data)
    }

    static func remove(report: UUID, subject: UUID) {
        if let url = try? file(report: report, subject: subject) { try? FileManager.default.removeItem(at: url) }
    }

    /// Appelée avec l'effacement des rapports dans Réglages.
    static func erase(subject: UUID) {
        if let url = try? directory(subject: subject) { try? FileManager.default.removeItem(at: url) }
    }
}
