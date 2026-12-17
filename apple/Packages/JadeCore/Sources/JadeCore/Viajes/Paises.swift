import Foundation

public enum Continente: String, CaseIterable, Sendable { case europa, america, africa, asia, oceania }

public struct Pais: Identifiable, Hashable, Sendable {
    public let codigo: String
    public let nombre: String
    public let continente: Continente
    public var id: String { codigo }
}

/// Países incluidos en la app. Los nombres los da el sistema en español; el continente, esta tabla.
/// Los países a caballo entre dos continentes van al que se les suele atribuir (Rusia a Europa, Turquía a Asia).
public enum Paises {
    /// Escocia tiene parche propio en el lienzo, aunque no sea un país ISO.
    public static let escocia = "GB-SCT"

    private static let porContinente: [Continente: String] = [
        .europa: "AD AL AT BA BE BG BY CH CY CZ DE DK EE ES FI FR GB GR HR HU IE IS IT LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS RU SE SI SK SM UA VA XK GL FO GI",
        .america: "AG AR BB BO BR BS BZ CA CL CO CR CU DM DO EC GD GT GY HN HT JM KN LC MX NI PA PE PR PY SR SV TT US UY VC VE AW CW",
        .africa: "AO BF BI BJ BW CD CF CG CI CM CV DJ DZ EG ER ET GA GH GM GN GQ GW KE KM LR LS LY MA MG ML MR MU MW MZ NA NE NG RW SC SD SL SN SO SS ST SZ TD TG TN TZ UG ZA ZM ZW RE",
        .asia: "AE AF AM AZ BD BH BN BT CN GE HK ID IL IN IQ IR JO JP KG KH KP KR KW KZ LA LB LK MM MN MO MV MY NP OM PH PK PS QA SA SG SY TH TJ TL TM TR TW UZ VN YE",
        .oceania: "AU FJ FM KI MH NR NZ PF PG PW SB TO TV VU WS NC CK",
    ]

    public static let todos: [Pais] = {
        let locale = Locale(identifier: "es_ES")
        var lista = porContinente.flatMap { continente, codigos in
            codigos.split(separator: " ").map { c in Pais(codigo: String(c), nombre: locale.localizedString(forRegionCode: String(c)) ?? String(c), continente: continente) }
        }
        lista.append(Pais(codigo: escocia, nombre: "Escocia", continente: .europa))
        return lista.sorted { $0.nombre.compare($1.nombre, locale: locale) == .orderedAscending }
    }()

    private static let indice = Dictionary(uniqueKeysWithValues: todos.map { ($0.codigo, $0) })

    public static func buscar(_ codigo: String) -> Pais? { indice[codigo] }
}
