import JadeCore
import SwiftUI

/// Pantallas de dinero a las que se llega desde otra pantalla de dinero. Se navega por valor, con los destinos en la raíz de
/// cada pestaña: con `NavigationLink { Pantalla() }` desde una pantalla ya apilada, SwiftUI entra en un bucle de `body`
/// sin fin (la app se queda congelada). Toda la cadena tiene que ir por valor, también la primera pantalla: si no, la
/// siguiente se apila por debajo de ella.
enum RutaFinanzas: Hashable {
    case dineroComun
    case personal
    case suscripciones(ScopeKind)
    case recurrentes(ScopeKind)
    case cuenta(FinAccount)
    case movimientos(ScopeKind)
}

extension View {
    func destinosFinanzas() -> some View {
        navigationDestination(for: RutaFinanzas.self) { ruta in
            switch ruta {
            case .dineroComun: DineroComunView()
            case .personal: PersonalView()
            case .suscripciones(let ambito): SuscripcionesView(ambito: ambito)
            case .recurrentes(let ambito): RecurrentesView(ambito: ambito)
            case .cuenta(let cuenta): CuentaView(cuenta: cuenta)
            case .movimientos(let ambito): MovimientosView(cuenta: nil, ambito: ambito)
            }
        }
    }
}
