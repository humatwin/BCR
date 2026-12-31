import Foundation

/// Petit réseau entraîné sur les contacts de simple de ShuttleSet.
/// Entrées en secondes et en mètres. Les services et les fins au sol ont un traitement distinct.
struct StrokeClassifier: Decodable, Sendable {
    fileprivate struct Layer: Decodable, Sendable {
        let w: [[Double]]
        let b: [Double]

        /// Sortie de la couche, sans activation.
        func callAsFunction(_ x: [Double]) -> [Double] {
            w.indices.map { row in zip(w[row],x).reduce(b[row]) { $0 + $1.0 * $1.1 } }
        }
    }
    private let classes: [RallyTag.Shot]
    private let mean: [Double]
    private let scale: [Double]
    private let layers: [Layer]
    /// Dit d'une cassure de la trajectoire si c'est une frappe du joueur proche, du joueur
    /// éloigné, ou ni l'une ni l'autre. Mesures : ANALYSTE.md, « Frappes et coups appris ».
    private let contacts: NetPool
    /// Nomme le coup d'après le vol mesuré en mètres. Mêmes classes que `layers`.
    private let flights: NetPool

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
        guard width == model.classes.count, model.contacts.valid(inputs:56,outputs:3),
              model.flights.valid(inputs:50,outputs:width) else { throw AnalystError.unavailable }
        return model
    }

    fileprivate static func softmax(_ x: [Double]) -> [Double] {
        let top = x.max() ?? 0, e = x.map { exp($0-top) }, sum = e.reduce(0,+)
        return e.map { $0/sum }
    }

    private func families(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?,
                          previous: FloorPoint?) -> [Double] {
        let raw = [flight,abs(from.y-6.7),abs(to.y-6.7),abs(from.x-to.x),
                   incoming ?? mean[4],previous.map { abs($0.y-6.7) } ?? mean[5]]
        var x = raw.indices.map { (raw[$0]-mean[$0])/scale[$0] }
        for (i,layer) in layers.enumerated() {
            x = layer(x)
            if i < layers.count-1 { x = x.map { max(0,$0) } }
        }
        return Self.softmax(x)
    }

    private func best(_ p: [Double], least: (RallyTag.Shot) -> Double) -> RallyTag.Shot {
        guard let k = p.indices.max(by:{ p[$0] < p[$1] }), p[k] >= least(classes[k]) else { return .unknown }
        return classes[k]
    }

    func predict(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?,
                 previous: FloorPoint?) -> RallyTag.Shot {
        guard (0.18...3).contains(flight) else { return .unknown }
        return best(families(flight:flight,from:from,to:to,incoming:incoming,previous:previous)) { $0 == .drive ? 0.73 : 0.6 }
    }

    /// Coup d'après la forme du vol, en simple. `receiver` : la frappe suivante est celle de l'adversaire.
    /// `last` : aucune frappe ne suit. `shape` et `before` viennent de `LowCamera.shape`.
    func predict(flight: Double, from: FloorPoint, to: FloorPoint, incoming: Double?, previous: FloorPoint?,
                 receiver: Bool, last: Bool, shape: [Double], before: [Double]) -> RallyTag.Shot {
        let old = families(flight:flight,from:from,to:to,incoming:incoming,previous:previous)
        let x = [min(flight,3),incoming.map { min($0,3) } ?? 1,incoming == nil ? 0 : 1,
                 abs(from.y-6.7),abs(to.y-6.7),abs(from.x-to.x),previous.map { abs($0.y-6.7) } ?? 3.6,
                 receiver ? 1 : 0,last ? 1 : 0] + shape + before + old.map { log($0+1e-3) }
        return best(flights(x)) { _ in 0.5 }
    }

    /// Logarithme du rapport entre « frappe de ce joueur » et « pas une frappe ».
    func contact(_ features: [Double]) -> (near: Double, far: Double) {
        let l = contacts(features).map { log($0+1e-6) }
        return (l[1]-l[0],l[2]-l[0])
    }
}

/// Petits réseaux moyennés, à une couche cachée. Rend une probabilité par classe.
struct NetPool: Decodable, Sendable {
    private let mean: [Double]
    private let scale: [Double]
    private let nets: [[StrokeClassifier.Layer]]

    func valid(inputs: Int, outputs: Int) -> Bool {
        mean.count == inputs && scale.count == inputs && scale.allSatisfy { $0 > 0 } && !nets.isEmpty &&
            nets.allSatisfy { net in
                net.count == 2 && net[0].w.allSatisfy { $0.count == inputs } && net[0].b.count == net[0].w.count &&
                    net[1].w.count == outputs && net[1].b.count == outputs && net[1].w.allSatisfy { $0.count == net[0].b.count }
            }
    }

    func callAsFunction(_ raw: [Double]) -> [Double] {
        let x = raw.indices.map { max(-5,min(5,(raw[$0]-mean[$0])/scale[$0])) }
        var p = [Double]()
        for net in nets {
            let q = StrokeClassifier.softmax(net[1](net[0](x).map { max(0,$0) }))
            p = p.isEmpty ? q : zip(p,q).map(+)
        }
        return p.map { $0/Double(nets.count) }
    }
}
