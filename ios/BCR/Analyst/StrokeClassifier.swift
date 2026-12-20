import Foundation

/// Petit réseau entraîné sur les contacts de simple de ShuttleSet.
/// Entrées en secondes et en mètres. Les services et les fins au sol ont un traitement distinct.
struct StrokeClassifier: Decodable, Sendable {
    private struct Layer: Decodable, Sendable {
        let w: [[Double]]
        let b: [Double]
    }
    private let classes: [RallyTag.Shot]
    private let mean: [Double]
    private let scale: [Double]
    private let layers: [Layer]

    static func load() throws -> StrokeClassifier {
        guard let url = Bundle.main.url(forResource:"AnalystShots",withExtension:"json") else {
            throw AnalystError.unavailable
        }
        let model = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        var width = 6
        guard model.mean.count == width, model.scale.count == width, model.scale.allSatisfy({ $0 > 0 }),
              !model.classes.isEmpty, !model.layers.isEmpty else { throw AnalystError.unavailable }
        for layer in model.layers {
            guard layer.b.count == layer.w.count, layer.w.allSatisfy({ $0.count == width }) else {
                throw AnalystError.unavailable
            }
            width = layer.b.count
        }
        guard width == model.classes.count else { throw AnalystError.unavailable }
        return model
    }

    func predict(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?,
                 previous: FloorPoint?) -> RallyTag.Shot {
        guard (0.18...3).contains(flight) else { return .unknown }
        let raw = [flight,abs(from.y-6.7),abs(to.y-6.7),abs(from.x-to.x),
                   incoming ?? mean[4],previous.map { abs($0.y-6.7) } ?? mean[5]]
        var x = raw.indices.map { (raw[$0]-mean[$0])/scale[$0] }
        for (i,layer) in layers.enumerated() {
            x = layer.w.indices.map { row in
                let sum = zip(layer.w[row],x).reduce(layer.b[row]) { $0 + $1.0 * $1.1 }
                return i == layers.count-1 ? sum : max(0,sum)
            }
        }
        guard let k = x.indices.max(by:{ x[$0] < x[$1] }) else { return .unknown }
        let confidence = 1 / x.reduce(0) { $0 + exp($1-x[k]) }
        return confidence >= (classes[k] == .drive ? 0.73 : 0.6) ? classes[k] : .unknown
    }
}
