import JadeCore
import JadeUI
import SwiftUI

extension AppModel {
    @MainActor func repoPlanFinanzas() -> PlanFinanzasRepository? {
        guard let id = yoId else { return nil }
        return PlanFinanzasRepository(context: container.mainContext, currentUserId: id)
    }
}

extension BudgetPeriod {
    var titulo: LocalizedStringKey { self == .monthly ? "Mensual" : "Anual" }
}

/// Crear o cambiar el presupuesto de una categoría de gasto (uno por categoría y periodo).
struct PresupuestoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let categorias: [FinCategory]
    var presupuesto: FinBudget?
    @State private var categoria: FinCategory?
    @State private var periodo: BudgetPeriod = .monthly
    @State private var importe = ""
    @State private var arrastre = false
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    private var raices: [FinCategory] {
        let g = categorias.filter { $0.kind == .expense }
        return g.filter { $0.parentId == nil }.sorted { $0.createdAt < $1.createdAt } + g.filter { $0.parentId != nil }.sorted { $0.name < $1.name }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(presupuesto == nil ? "Nuevo presupuesto" : "Editar presupuesto").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if presupuesto == nil {
                    Text("Categoría").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(raices) { c in Chip(LocalizedStringKey(c.parentId == nil ? c.name : "· \(c.name)"), activo: categoria?.id == c.id) { categoria = c } } }
                } else if let c = categoria {
                    Text(verbatim: c.name).font(.jade(.title3)).foregroundStyle(JadeColor.text)
                }
                HStack(spacing: JadeSpacing.xs) {
                    ForEach(BudgetPeriod.allCases, id: \.self) { p in Chip(p.titulo, activo: periodo == p) { periodo = p } }
                }
                .disabled(presupuesto != nil).opacity(presupuesto == nil ? 1 : 0.5)
                Text(periodo == .monthly ? "Importe al mes" : "Importe al año").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("400,00", text: $importe, keyboard: .decimalPad)
                Toggle("Arrastrar lo que sobre al periodo siguiente", isOn: $arrastre).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if presupuesto != nil { JadeButton("Borrar presupuesto", variant: .secondary) { confirmandoBorrado = true } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .confirmationDialog("¿Borrar este presupuesto?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { borrar() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear {
            guard let p = presupuesto else { return }
            categoria = categorias.first { $0.id == p.categoryId }; periodo = p.period; arrastre = p.rollover
            importe = p.amount.formatted().replacingOccurrences(of: "\u{00A0}€", with: "")
        }
    }

    private func guardar() {
        guard let categoria else { aviso = "Elige una categoría."; return }
        guard let m = Money.parse(importe), m.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
        do { try model.repoPlanFinanzas()?.crearPresupuesto(categoria: categoria, importe: m, periodo: periodo, rollover: arrastre); model.actualizarPendientes(); model.pedirSync(); dismiss() }
        catch { aviso = "No se ha podido guardar." }
    }

    private func borrar() {
        guard let p = presupuesto else { return }
        try? model.repoPlanFinanzas()?.borrar(presupuesto: p)
        model.actualizarPendientes(); model.pedirSync(); dismiss()
    }
}

/// Crear un objetivo de ahorro.
struct ObjetivoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var ambito: ScopeKind = .personal
    @State private var nombre = ""
    @State private var meta = ""
    @State private var conFecha = false
    @State private var fecha = Calendar.jade.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var color = "#CDEB9B"
    @State private var aviso: LocalizedStringKey?
    private let colores = ["#CDEB9B", "#B4CEDA", "#E9BFCB", "#F2C85B", "#F0B89E"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Nuevo objetivo").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Nombre (Bici de gravel, Colchón…)", text: $nombre, capitalization: .sentences)
                Text("Cuánto quieres reunir").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("1.800,00", text: $meta, keyboard: .decimalPad)
                Toggle("Con fecha prevista", isOn: $conFecha).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if conFecha { DatePicker("Para el", selection: $fecha, in: Date.now..., displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep) }
                HStack(spacing: JadeSpacing.sm) {
                    ForEach(colores, id: \.self) { c in
                        Button { color = c } label: {
                            Circle().fill(Color(hexString: c)).frame(width: 40, height: 40)
                                .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: color == c ? 4 : JadeMetrics.borderWidth) }
                        }
                        .accessibilityLabel("Color").accessibilityAddTraits(color == c ? .isSelected : [])
                    }
                }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Crear objetivo") { crear() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }

    private func crear() {
        let n = nombre.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { aviso = "Ponle un nombre al objetivo."; return }
        guard let m = Money.parse(meta), m.cents > 0 else { aviso = "Escribe una meta mayor que cero."; return }
        do { try model.repoPlanFinanzas()?.crearObjetivo(nombre: n, meta: m, fechaMeta: conFecha ? fecha : nil, color: color, ambito: ambito); model.actualizarPendientes(); model.pedirSync(); dismiss() }
        catch { aviso = "No se ha podido crear." }
    }
}

/// Aportar a un objetivo o retirar de él. Al cumplirse la meta, `alCumplir` lo celebra.
struct AportarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let objetivo: FinGoal
    let progreso: Objetivos.Progreso
    var alCumplir: () -> Void = {}
    @State private var importe = ""
    @State private var retirando = false
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(verbatim: objetivo.name).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Text(verbatim: "\(model.dinero(progreso.ahorrado)) de \(model.dinero(progreso.meta))").font(.jade(.title3)).foregroundStyle(JadeColor.textSecondary).monospacedDigit()
                if let ritmo = Objetivos.ritmoMensual(objetivo, progreso: progreso, hoy: .now) {
                    Text("Para llegar a tiempo: \(model.dinero(ritmo)) al mes.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                }
                HStack(spacing: JadeSpacing.xs) {
                    Chip("Aportar", activo: !retirando) { retirando = false }
                    Chip("Retirar", activo: retirando) { retirando = true }
                }
                JadeTextField("Importe (50,00)", text: $importe, keyboard: .decimalPad)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton(retirando ? "Retirar" : "Aportar") { aplicar() }
                JadeButton("Borrar objetivo", variant: .secondary) { confirmandoBorrado = true }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .confirmationDialog("¿Borrar «\(objetivo.name)» y sus aportaciones?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar objetivo", role: .destructive) { try? model.repoPlanFinanzas()?.borrar(objetivo: objetivo); model.actualizarPendientes(); model.pedirSync(); dismiss() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func aplicar() {
        guard let m = Money.parse(importe), m.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
        do {
            let cumplido = try model.repoPlanFinanzas()?.aportar(retirando ? -m : m, a: objetivo) ?? false
            model.actualizarPendientes(); model.pedirSync()
            dismiss()
            if cumplido { alCumplir() }
        } catch { aviso = "No se ha podido guardar." }
    }
}

/// Crear un movimiento recurrente (cuota, nómina, ahorro mensual…).
struct ReglaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let cuentas: [FinAccount]
    let categorias: [FinCategory]
    @State private var tipo: RecurringType = .expense
    @State private var importe = ""
    @State private var cuenta: FinAccount?
    @State private var destino: FinAccount?
    @State private var categoria: FinCategory?
    @State private var descripcion = ""
    @State private var frecuencia: Recurrencia.Frecuencia = .monthly
    @State private var primera = Date.now
    @State private var automatica = true
    @State private var aviso: LocalizedStringKey?

    private var activas: [FinAccount] { cuentas.filter { !$0.archived } }
    private var delTipo: [FinCategory] { categorias.filter { $0.kind == (tipo == .income ? .income : .expense) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Movimiento recurrente").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                HStack(spacing: JadeSpacing.xs) {
                    Chip("Gasto", activo: tipo == .expense) { tipo = .expense; categoria = nil }
                    Chip("Ingreso", activo: tipo == .income) { tipo = .income; categoria = nil }
                    if activas.count > 1 { Chip("Transferencia", activo: tipo == .transfer) { tipo = .transfer; categoria = nil } }
                }
                JadeTextField("Importe (39,90)", text: $importe, keyboard: .decimalPad)
                JadeTextField("Descripción (Gimnasio, Alquiler…)", text: $descripcion, capitalization: .sentences)
                Text(tipo == .transfer ? "Desde" : "Cuenta").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(activas) { c in Chip(LocalizedStringKey(c.name), activo: cuenta?.id == c.id) { cuenta = c } } }
                if tipo == .transfer {
                    Text("Hacia").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(activas.filter { $0.id != cuenta?.id }) { c in Chip(LocalizedStringKey(c.name), activo: destino?.id == c.id) { destino = c } } }
                } else {
                    Text("Categoría").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(delTipo) { c in Chip(LocalizedStringKey(c.parentId == nil ? c.name : "· \(c.name)"), activo: categoria?.id == c.id) { categoria = categoria?.id == c.id ? nil : c } } }
                }
                Text("Se repite").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                HStack(spacing: JadeSpacing.xs) {
                    Chip("Cada semana", activo: frecuencia == .weekly) { frecuencia = .weekly }
                    Chip("Cada mes", activo: frecuencia == .monthly) { frecuencia = .monthly }
                    Chip("Cada año", activo: frecuencia == .yearly) { frecuencia = .yearly }
                }
                DatePicker("Primera vez", selection: $primera, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep)
                Toggle("Crear el movimiento solo (si no, te aviso)", isOn: $automatica).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear { cuenta = activas.first }
    }

    private func guardar() {
        guard let m = Money.parse(importe), m.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
        guard let cuenta else { aviso = "Elige una cuenta."; return }
        if tipo == .transfer, destino == nil || destino?.id == cuenta.id { aviso = "Elige la cuenta de destino."; return }
        do {
            try model.repoPlanFinanzas()?.crearRegla(tipo: tipo, importe: m, cuenta: cuenta, destino: destino, categoria: categoria, descripcion: descripcion, rrule: "FREQ=\(frecuencia.rawValue)", primera: primera, automatica: automatica)
            _ = try model.repoPlanFinanzas()?.aplicarVencidas()
            model.actualizarPendientes(); model.pedirSync(); dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}
