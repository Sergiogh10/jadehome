import JadeCore
import JadeUI
import SwiftUI

/// Crear o editar una cuenta. El saldo inicial de una deuda se escribe en positivo («lo que debo»); se guarda en negativo.
struct CuentaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var cuenta: FinAccount?
    var ambito: ScopeKind = .personal
    @State private var nombre = ""
    @State private var tipo: AccountType = .checking
    @State private var entidad = ""
    @State private var saldo = ""
    @State private var enPatrimonio = true
    @State private var aviso: LocalizedStringKey?

    private var esDeuda: Bool { tipo.esDeuda }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(cuenta == nil ? "Nueva cuenta" : "Editar cuenta").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Nombre (Cuenta nómina, Cartera…)", text: $nombre, capitalization: .sentences)
                Text("Tipo").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) {
                    ForEach(AccountType.allCases, id: \.self) { t in Chip(t.titulo, activo: tipo == t) { tipo = t } }
                }
                JadeTextField("Banco o entidad (opcional)", text: $entidad, capitalization: .sentences)
                Text(esDeuda ? "Lo que debes ahora" : (cuenta == nil ? "Saldo actual" : "Saldo inicial")).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("0,00", text: $saldo, keyboard: .decimalPad)
                Toggle("Contar en el patrimonio neto", isOn: $enPatrimonio).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            guard let c = cuenta else { return }
            nombre = c.name; tipo = c.type; entidad = c.institution ?? ""; enPatrimonio = c.includeInNetWorth
            saldo = c.openingBalanceCents == 0 ? "" : Money(cents: abs(c.openingBalanceCents)).formatted().replacingOccurrences(of: " €", with: "").replacingOccurrences(of: "\u{00a0}€", with: "")
        }
    }

    private func guardar() {
        let n = nombre.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { aviso = "Ponle un nombre a la cuenta."; return }
        let importe = saldo.trimmingCharacters(in: .whitespaces).isEmpty ? Money.zero : Money.parse(saldo)
        guard let importe else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
        guard let repo = model.repoFinanzas() else { return }
        do {
            if let c = cuenta {
                c.name = n; c.type = tipo; c.institution = entidad.isEmpty ? nil : entidad; c.includeInNetWorth = enPatrimonio
                c.isLiability = tipo.esDeuda
                c.openingBalance = tipo.esDeuda ? Money(cents: -abs(importe.cents)) : importe
                try repo.guardar(c)
            } else {
                let c = try repo.crearCuenta(nombre: n, tipo: tipo, saldoInicial: importe, entidad: entidad.isEmpty ? nil : entidad, ambito: ambito)
                if !enPatrimonio { c.includeInNetWorth = false; try repo.guardar(c) }
            }
            model.actualizarPendientes(); model.pedirSync()
            dismiss()
        } catch { aviso = "No se ha podido guardar. Inténtalo de nuevo." }
    }
}

/// Cuadrar el saldo con la realidad: crea un ajuste por la diferencia.
struct AjusteSaldoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let cuenta: FinAccount
    let saldoActual: Money
    @State private var real = ""
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Ajustar saldo").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            Text("Según la app hay \(model.dinero(saldoActual)). Escribe lo que hay de verdad y creamos un ajuste por la diferencia.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            JadeTextField("Saldo real", text: $real, keyboard: .decimalPad)
            if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
            JadeButton("Ajustar") { ajustar() }
            JadeButton("Cancelar", variant: .secondary) { dismiss() }
            Spacer(minLength: 0)
        }
        .padding(JadeSpacing.screenMargin)
        .background(JadeColor.bg)
        .presentationDetents([.medium])
    }

    private func ajustar() {
        guard let m = Money.parse(real), let repo = model.repoFinanzas() else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
        do { try repo.ajustarSaldo(de: cuenta, a: m); model.actualizarPendientes(); model.pedirSync(); dismiss() } catch { aviso = "No se ha podido ajustar." }
    }
}
