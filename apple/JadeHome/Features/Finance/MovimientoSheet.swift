import JadeCore
import JadeUI
import SwiftUI

/// Anotar o editar un gasto, un ingreso o una transferencia entre cuentas propias.
struct MovimientoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let cuentas: [FinAccount]
    let categorias: [FinCategory]
    var cuentaInicial: FinAccount?
    var movimiento: FinTransaction?

    enum Modo: Hashable { case gasto, ingreso, transferencia }
    @State private var modo: Modo = .gasto
    @State private var importe = ""
    @State private var cuenta: FinAccount?
    @State private var destino: FinAccount?
    @State private var categoria: FinCategory?
    @State private var descripcion = ""
    @State private var fecha = Date.now
    @State private var pendiente = false
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    private var tipo: TransactionType { modo == .gasto ? .expense : (modo == .ingreso ? .income : .transfer) }
    private var activas: [FinAccount] { cuentas.filter { !$0.archived } }
    private var categoriasDelTipo: [FinCategory] {
        let k: CategoryKind = modo == .ingreso ? .income : .expense
        let delTipo = categorias.filter { $0.kind == k }
        let raices = delTipo.filter { $0.parentId == nil }.sorted { $0.createdAt < $1.createdAt }
        return raices.flatMap { r in [r] + delTipo.filter { $0.parentId == r.id }.sorted { $0.name < $1.name } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(movimiento == nil ? "Anotar movimiento" : "Editar movimiento").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if movimiento?.type == .adjustment {
                    Text("Es un ajuste de saldo. Puedes cambiar la fecha o borrarlo.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                } else {
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("Gasto", activo: modo == .gasto) { modo = .gasto; categoria = nil }
                        Chip("Ingreso", activo: modo == .ingreso) { modo = .ingreso; categoria = nil }
                        if activas.count > 1 { Chip("Transferencia", activo: modo == .transferencia) { modo = .transferencia; categoria = nil } }
                    }
                    JadeTextField("Importe (12,50)", text: $importe, keyboard: .decimalPad)
                    Text(modo == .transferencia ? "Desde" : "Cuenta").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(activas) { c in Chip(LocalizedStringKey(c.name), activo: cuenta?.id == c.id) { cuenta = c } } }
                    if modo == .transferencia {
                        Text("Hacia").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                        FlowLayout(spacing: JadeSpacing.xs) { ForEach(activas.filter { $0.id != cuenta?.id }) { c in Chip(LocalizedStringKey(c.name), activo: destino?.id == c.id) { destino = c } } }
                    } else {
                        Text("Categoría").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                        FlowLayout(spacing: JadeSpacing.xs) {
                            ForEach(categoriasDelTipo) { c in Chip(LocalizedStringKey(c.parentId == nil ? c.name : "· \(c.name)"), activo: categoria?.id == c.id) { categoria = categoria?.id == c.id ? nil : c } }
                        }
                    }
                    JadeTextField("Descripción (opcional)", text: $descripcion, capitalization: .sentences)
                    Toggle("Pendiente (aún no cuenta en el saldo)", isOn: $pendiente).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                }
                DatePicker("Fecha", selection: $fecha, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                if movimiento?.type != .adjustment || movimiento == nil { JadeButton("Guardar") { guardar() } } else { JadeButton("Guardar fecha") { guardar() } }
                if movimiento != nil { JadeButton("Borrar movimiento", variant: .secondary) { confirmandoBorrado = true } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .confirmationDialog("¿Borrar este movimiento?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { borrar() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear { cargar() }
    }

    private func cargar() {
        guard let m = movimiento else { cuenta = cuentaInicial ?? activas.first; return }
        modo = m.type == .income ? .ingreso : (m.type == .transfer ? .transferencia : .gasto)
        importe = Money(cents: m.amountCents).formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "")
        cuenta = cuentas.first { $0.id == m.accountId }
        destino = cuentas.first { $0.id == m.transferAccountId }
        categoria = categorias.first { $0.id == m.categoryId }
        descripcion = m.details ?? ""; pendiente = m.isPending; fecha = m.day ?? .now
    }

    private func guardar() {
        guard let repo = model.repoFinanzas() else { return }
        do {
            if let m = movimiento {
                m.date = DiaCalendario.texto(fecha)
                if m.type != .adjustment {
                    guard let imp = Money.parse(importe), imp.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
                    guard let cuenta else { aviso = "Elige una cuenta."; return }
                    if modo == .transferencia {
                        guard let destino, destino.id != cuenta.id else { aviso = "Elige la cuenta de destino."; return }
                        m.transferAccountId = destino.id; m.categoryId = nil
                    } else { m.transferAccountId = nil; m.categoryId = categoria?.id }
                    m.type = tipo; m.amountCents = imp.cents; m.accountId = cuenta.id; m.scopeRaw = cuenta.scopeRaw
                    m.details = descripcion.trimmingCharacters(in: .whitespaces).isEmpty ? nil : descripcion.trimmingCharacters(in: .whitespaces); m.isPending = pendiente
                }
                try repo.guardar(m)
            } else {
                guard let imp = Money.parse(importe), imp.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
                guard let cuenta else { aviso = "Elige una cuenta."; return }
                if modo == .transferencia {
                    guard let destino, destino.id != cuenta.id else { aviso = "Elige la cuenta de destino."; return }
                    try repo.transferir(imp, de: cuenta, a: destino, descripcion: descripcion, fecha: fecha)
                } else {
                    try repo.anotar(tipo, importe: imp, en: cuenta, categoria: categoria, descripcion: descripcion, fecha: fecha, pendiente: pendiente)
                }
            }
            model.actualizarPendientes(); model.pedirSync()
            dismiss()
        } catch { aviso = "No se ha podido guardar. Inténtalo de nuevo." }
    }

    private func borrar() {
        guard let m = movimiento, let repo = model.repoFinanzas() else { return }
        try? repo.borrar(movimiento: m)
        model.actualizarPendientes(); model.pedirSync()
        dismiss()
    }
}
