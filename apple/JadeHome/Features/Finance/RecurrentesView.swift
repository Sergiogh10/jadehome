import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Movimientos recurrentes: los que se crean solos y los que avisan.
struct RecurrentesView: View {
    @Environment(AppModel.self) private var model
    var ambito: ScopeKind = .personal
    @Query(filter: #Predicate<FinRecurringRule> { $0.deletedAt == nil }, sort: \FinRecurringRule.nextDate) private var todasReglas: [FinRecurringRule]
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil }) private var todasCuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil }) private var todasCategorias: [FinCategory]
    @State private var creando = false
    @State private var borrando: FinRecurringRule?

    private var reglas: [FinRecurringRule] { todasReglas.filter { $0.scopeRaw == ambito.rawValue } }
    private var cuentas: [FinAccount] { todasCuentas.filter { $0.scopeRaw == ambito.rawValue } }
    private var categorias: [FinCategory] { todasCategorias.filter { $0.scopeRaw == ambito.rawValue } }
    private var avisos: [FinRecurringRule] { reglas.filter { !$0.autoCreate && $0.activa && $0.nextDate <= DiaCalendario.texto(.now) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Recurrentes", ambito: ambito == .family ? .family : .personal)
                if reglas.isEmpty {
                    EmptyState(symbol: "repeat", title: "Nada se repite todavía", message: "Añade la nómina, el alquiler o una suscripción y se anotarán solos cada vez.", actionTitle: "Añadir uno") { creando = true }
                } else {
                    if !avisos.isEmpty {
                        Text("Pendientes de confirmar").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                        ForEach(avisos) { r in aviso(r) }
                    }
                    Text("Todos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                    JadeCard {
                        VStack(spacing: 0) {
                            ForEach(reglas) { r in
                                Button { borrando = r } label: { fila(r) }.buttonStyle(.plain)
                            }
                        }
                    }
                    JadeButton("Añadir recurrente") { creando = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $creando) { ReglaSheet(cuentas: cuentas, categorias: categorias) }
        .confirmationDialog("¿Borrar este movimiento recurrente?", isPresented: .constant(borrando != nil), titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let b = borrando { try? model.repoPlanFinanzas()?.borrar(regla: b); model.actualizarPendientes(); model.pedirSync() }; borrando = nil }
            Button("Cancelar", role: .cancel) { borrando = nil }
        } message: { Text("Los movimientos que ya creó se quedan.") }
    }

    private func fila(_ r: FinRecurringRule) -> some View {
        HStack(spacing: JadeSpacing.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: r.details ?? String(localized: "Sin descripción")).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                Text(verbatim: "\(r.autoCreate ? String(localized: "Automático") : String(localized: "Con aviso")) · \(r.activa ? String(localized: "Próximo \(diaCorto(r.nextDate))") : String(localized: "Terminado"))").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
            Spacer()
            Text(verbatim: (r.type == .income ? "+" : (r.type == .expense ? "−" : "")) + model.dinero(r.amount)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
        }
        .frame(minHeight: JadeMetrics.minTapTarget + 8)
    }

    private func aviso(_ r: FinRecurringRule) -> some View {
        JadeCard(fill: JadeColor.sun) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text(verbatim: "\(r.details ?? String(localized: "Movimiento")) · \(model.dinero(r.amount)) · \(diaCorto(r.nextDate))").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink)
                HStack(spacing: JadeSpacing.xs) {
                    JadeButton("Confirmar") { try? model.repoPlanFinanzas()?.confirmar(r); model.actualizarPendientes(); model.pedirSync() }
                    JadeButton("Saltar", variant: .secondary) { try? model.repoPlanFinanzas()?.saltar(r); model.actualizarPendientes(); model.pedirSync() }
                }
            }
        }
    }
}
