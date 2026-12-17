import Charts
import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Evolución del patrimonio (12 meses) e ingresos/gastos (6 meses), con Swift Charts (lienzo `FinMobile`/`FinDesktop`).
struct GraficosFinanzas: View {
    @Environment(AppModel.self) private var model
    let cuentas: [FinAccount]
    let movimientos: [FinTransaction]
    let valoraciones: [FinValuation]
    @State private var porAños = false

    private var puntos: [Finanzas.PuntoPatrimonio] {
        porAños ? Finanzas.evolucionAnual(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, hoy: .now)
                : Finanzas.evolucionPatrimonio(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, meses: 12, hoy: .now)
    }
    private var meses: [Finanzas.IngresoGastoMes] { Finanzas.ingresosGastosPorMes(movimientos: movimientos, meses: 6, hoy: .now) }
    private func etiqueta(_ m: String) -> String {
        guard m.count > 4, let d = DiaCalendario.fecha(m + "-01") else { return m }
        return d.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "es_ES")))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Evolución").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    Text("Patrimonio").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("12 meses", activo: !porAños) { porAños = false }
                        Chip("Por años", activo: porAños) { porAños = true }
                    }
                    Chart(puntos) { p in
                        AreaMark(x: .value("Mes", p.mes), y: .value("Patrimonio", Double(p.valor.cents) / 100)).foregroundStyle(JadeColor.lime.opacity(0.5))
                        PointMark(x: .value("Mes", p.mes), y: .value("Patrimonio", Double(p.valor.cents) / 100)).foregroundStyle(JadeColor.jadeDeep).symbolSize(porAños ? 60 : 0)
                        LineMark(x: .value("Mes", p.mes), y: .value("Patrimonio", Double(p.valor.cents) / 100)).foregroundStyle(JadeColor.jadeDeep).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    .chartXAxis { AxisMarks(values: puntos.enumerated().filter { porAños || $0.offset % 3 == 0 }.map(\.element.mes)) { v in AxisValueLabel { if let m = v.as(String.self) { Text(verbatim: etiqueta(m)) } } } }
                    .chartYAxis(model.ajustes.hideAmounts ? .hidden : .automatic)
                    .frame(height: 160)
                    .accessibilityLabel("Gráfico de la evolución del patrimonio")
                    .accessibilityValue(Text(verbatim: puntos.last.map { model.dinero($0.valor) } ?? ""))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    Text("Ingresos y gastos, últimos 6 meses").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    Chart {
                        ForEach(meses) { m in
                            BarMark(x: .value("Mes", m.mes), y: .value("Importe", Double(m.ingresos.cents) / 100)).foregroundStyle(by: .value("Tipo", "Ingresos")).position(by: .value("Tipo", "Ingresos"))
                            BarMark(x: .value("Mes", m.mes), y: .value("Importe", Double(m.gastos.cents) / 100)).foregroundStyle(by: .value("Tipo", "Gastos")).position(by: .value("Tipo", "Gastos"))
                        }
                    }
                    .chartForegroundStyleScale(["Ingresos": JadeColor.jadeDeep, "Gastos": JadeColor.terracotta])
                    .chartXAxis { AxisMarks { v in AxisValueLabel { if let m = v.as(String.self) { Text(verbatim: etiqueta(m)) } } } }
                    .chartYAxis(model.ajustes.hideAmounts ? .hidden : .automatic)
                    .frame(height: 160)
                    .accessibilityLabel("Gráfico de ingresos y gastos por mes")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Valor actual de una inversión, fondo u otro activo (sin movimientos).
struct ValoracionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let cuenta: FinAccount
    let valorActual: Money
    @State private var valor = ""
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.md) {
            Text("Actualizar valor").font(.jade(.title1)).foregroundStyle(JadeColor.text)
            Text("Ahora figura \(model.dinero(valorActual)). Escribe lo que vale hoy: guardamos la valoración para ver cómo evoluciona.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            JadeTextField("Valor de hoy", text: $valor, keyboard: .decimalPad)
            if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
            JadeButton("Guardar valoración") {
                guard let m = Money.parse(valor), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
                do { try model.repoSuscripciones()?.valorar(cuenta, valor: m); model.actualizarPendientes(); model.pedirSync(); dismiss() } catch { aviso = "No se ha podido guardar." }
            }
            JadeButton("Cancelar", variant: .secondary) { dismiss() }
            Spacer(minLength: 0)
        }
        .padding(JadeSpacing.screenMargin).background(JadeColor.bg).presentationDetents([.medium])
    }
}

extension AppModel {
    @MainActor func repoSuscripciones() -> SuscripcionesRepository? {
        guard let id = yoId else { return nil }
        return SuscripcionesRepository(context: container.mainContext, currentUserId: id)
    }
}

extension BillingCycle {
    var titulo: LocalizedStringKey {
        switch self { case .weekly: "Semanal"; case .monthly: "Mensual"; case .quarterly: "Trimestral"; case .yearly: "Anual" }
    }
}
extension BillingCycle {
    var texto: String { switch self { case .weekly: String(localized: "Semanal"); case .monthly: String(localized: "Mensual"); case .quarterly: String(localized: "Trimestral"); case .yearly: String(localized: "Anual") } }
}
extension SubscriptionStatus {
    var texto: String { switch self { case .active: String(localized: "Activa"); case .trial: String(localized: "En prueba"); case .paused: String(localized: "En pausa"); case .cancelled: String(localized: "Cancelada") } }
}
extension SubscriptionStatus {
    var titulo: LocalizedStringKey {
        switch self { case .active: "Activa"; case .trial: "En prueba"; case .paused: "En pausa"; case .cancelled: "Cancelada" }
    }
}

struct SuscripcionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var ambito: ScopeKind = .personal
    @State private var nombre = ""
    @State private var importe = ""
    @State private var ciclo: BillingCycle = .monthly
    @State private var renovacion = Date.now
    @State private var enPrueba = false
    @State private var finPrueba = Calendar.jade.date(byAdding: .day, value: 14, to: .now) ?? .now
    @State private var medio = ""
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Nueva suscripción").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Nombre (Netflix, gimnasio…)", text: $nombre, capitalization: .sentences)
                JadeTextField("Importe (12,99)", text: $importe, keyboard: .decimalPad)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(BillingCycle.allCases, id: \.self) { c in Chip(c.titulo, activo: ciclo == c) { ciclo = c } } }
                DatePicker("Próxima renovación", selection: $renovacion, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep)
                Toggle("Es una prueba gratuita", isOn: $enPrueba).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if enPrueba { DatePicker("La prueba termina", selection: $finPrueba, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep) }
                JadeTextField("Con qué se paga (opcional: Tarjeta ··4417)", text: $medio)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") {
                    guard let m = Money.parse(importe) else { aviso = "No entiendo ese importe. Escríbelo así: 12,99"; return }
                    do {
                        let repo = model.repoSuscripciones()
                        if let nueva = try repo?.crear(nombre: nombre, importe: m, ciclo: ciclo, proximaRenovacion: renovacion, ambito: ambito, prueba: enPrueba ? finPrueba : nil), !medio.trimmingCharacters(in: .whitespaces).isEmpty {
                            nueva.paymentMethodLabel = String(medio.trimmingCharacters(in: .whitespaces).prefix(80))
                            try repo?.guardar(nueva)
                        }
                        model.actualizarPendientes(); model.pedirSync(); Task { await model.pedirPermisoAvisos() }; dismiss()
                    }
                    catch { aviso = "Ponle un nombre y un importe válido." }
                }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg).presentationDetents([.large])
    }
}

struct SuscripcionDetalle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let suscripcion: Subscription
    let historial: [SubscriptionPrice]
    @State private var nuevoPrecio = ""
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(verbatim: suscripcion.name).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Text(verbatim: "\(model.dinero(suscripcion.amount)) · \(suscripcion.cycle.texto) · \(suscripcion.status.texto)").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                Text("Próxima renovación: \(diaCorto(suscripcion.nextRenewal))").font(.jade(.body)).foregroundStyle(JadeColor.text)
                if suscripcion.status == .active || suscripcion.status == .trial {
                    JadeButton("Ya se ha cobrado") { try? model.repoSuscripciones()?.renovar(suscripcion); fin() }
                    HStack(spacing: JadeSpacing.xs) {
                        JadeTextField("Nuevo precio", text: $nuevoPrecio, keyboard: .decimalPad)
                        JadeButton("Cambiar", variant: .secondary) {
                            guard let m = Money.parse(nuevoPrecio) else { aviso = "No entiendo ese importe."; return }
                            try? model.repoSuscripciones()?.cambiarPrecio(suscripcion, a: m); fin()
                        }
                    }
                }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                if !historial.isEmpty {
                    Text("Historial de precios").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                    JadeCard {
                        VStack(spacing: 6) {
                            ForEach(Suscripciones.ordenado(historial).reversed()) { p in
                                HStack { Text(verbatim: diaCorto(p.effectiveFrom)).foregroundStyle(JadeColor.textSecondary); Spacer(); Text(verbatim: model.dinero(p.amount)).monospacedDigit().foregroundStyle(JadeColor.text) }.font(.jade(.body))
                            }
                        }
                    }
                }
                switch suscripcion.status {
                case .active, .trial: JadeButton("Pausar", variant: .secondary) { estado(.paused) }; JadeButton("Cancelar suscripción", variant: .secondary) { estado(.cancelled) }
                case .paused: JadeButton("Reactivar", variant: .secondary) { estado(.active) }
                case .cancelled: JadeButton("Reactivar", variant: .secondary) { estado(.active) }
                }
                JadeButton("Borrar", variant: .secondary) { confirmandoBorrado = true }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg).presentationDetents([.large])
        .confirmationDialog("¿Borrar «\(suscripcion.name)» y su historial?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { try? model.repoSuscripciones()?.eliminar(suscripcion); fin() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func estado(_ e: SubscriptionStatus) { try? model.repoSuscripciones()?.cambiarEstado(suscripcion, a: e); fin() }
    private func fin() { model.actualizarPendientes(); model.pedirSync(); dismiss() }
}
