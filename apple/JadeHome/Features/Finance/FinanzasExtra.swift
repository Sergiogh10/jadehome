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

    private var puntos: [Finanzas.PuntoPatrimonio] { Finanzas.evolucionPatrimonio(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, meses: 12, hoy: .now) }
    private var meses: [Finanzas.IngresoGastoMes] { Finanzas.ingresosGastosPorMes(movimientos: movimientos, meses: 6, hoy: .now) }
    private func etiqueta(_ m: String) -> String {
        guard let d = DiaCalendario.fecha(m + "-01") else { return m }
        return d.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "es_ES")))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Evolución").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    Text("Patrimonio, últimos 12 meses").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    Chart(puntos) { p in
                        AreaMark(x: .value("Mes", p.mes), y: .value("Patrimonio", Double(p.valor.cents) / 100)).foregroundStyle(JadeColor.lime.opacity(0.5))
                        LineMark(x: .value("Mes", p.mes), y: .value("Patrimonio", Double(p.valor.cents) / 100)).foregroundStyle(JadeColor.jadeDeep).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    .chartXAxis { AxisMarks(values: puntos.enumerated().filter { $0.offset % 3 == 0 }.map(\.element.mes)) { v in AxisValueLabel { if let m = v.as(String.self) { Text(verbatim: etiqueta(m)) } } } }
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

/// Suscripciones personales: renovaciones, pruebas, historial de precios y avisos.
struct SuscripcionesView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<Subscription> { $0.deletedAt == nil }, sort: \Subscription.nextRenewal) private var subs: [Subscription]
    @Query(filter: #Predicate<SubscriptionPrice> { $0.deletedAt == nil }) private var precios: [SubscriptionPrice]
    @State private var creando = false
    @State private var detalle: Subscription?

    private var vigentes: [Subscription] { subs.filter { $0.status != .cancelled } }
    private var canceladas: [Subscription] { subs.filter { $0.status == .cancelled } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Suscripciones", ambito: .personal)
                if subs.isEmpty {
                    EmptyState(symbol: "arrow.triangle.2.circlepath", title: "Sin suscripciones", message: "Apunta lo que se renueva solo y te avisamos antes del cobro.", actionTitle: "Añadir suscripción") { creando = true }
                } else {
                    resumen
                    let avisos = Suscripciones.avisos(subs, hoy: .now)
                    if !avisos.isEmpty {
                        ForEach(avisos) { s in
                            JadeCard(fill: JadeColor.sun) {
                                Text(verbatim: s.status == .trial ? String(localized: "La prueba de \(s.name) termina el \(diaCorto(s.trialEndsOn ?? s.nextRenewal))") : String(localized: "\(s.name) se renueva el \(diaCorto(s.nextRenewal)) · \(model.dinero(s.amount))"))
                                    .font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    JadeCard {
                        VStack(spacing: 0) { ForEach(vigentes) { s in Button { detalle = s } label: { fila(s) }.buttonStyle(.plain) } }
                    }
                    if !canceladas.isEmpty {
                        Text("Canceladas").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                        JadeCard { VStack(spacing: 0) { ForEach(canceladas) { s in Button { detalle = s } label: { fila(s) }.buttonStyle(.plain) } } }
                    }
                    JadeButton("Añadir suscripción") { creando = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $creando) { SuscripcionSheet() }
        .sheet(item: $detalle) { s in SuscripcionDetalle(suscripcion: s, historial: precios.filter { $0.subscriptionId == s.id }) }
    }

    private var resumen: some View {
        JadeCard(fill: JadeColor.dataPanel) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Cada mes").font(.jade(.label)).foregroundStyle(JadeColor.cream.opacity(0.8))
                Text(verbatim: model.dinero(Suscripciones.totalMensual(subs))).font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().foregroundStyle(JadeColor.cream)
                Text("\(model.dinero(Suscripciones.totalAnual(subs))) al año").font(.jade(.callout)).foregroundStyle(JadeColor.cream.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fila(_ s: Subscription) -> some View {
        let cambio = Suscripciones.ultimoCambio(precios.filter { $0.subscriptionId == s.id })
        return HStack(spacing: JadeSpacing.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: s.name).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                Text(verbatim: "\(s.status.texto) · \(s.cycle.texto) · \(diaCorto(s.nextRenewal))").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                if let c = cambio, c.ahora > c.antes { Text("Ha subido de \(model.dinero(c.antes))").font(.jade(.footnote)).foregroundStyle(JadeColor.danger) }
            }
            Spacer()
            Text(verbatim: model.dinero(s.amount)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
        }
        .frame(minHeight: JadeMetrics.minTapTarget + 8)
        .accessibilityElement(children: .combine)
    }
}

struct SuscripcionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nombre = ""
    @State private var importe = ""
    @State private var ciclo: BillingCycle = .monthly
    @State private var renovacion = Date.now
    @State private var enPrueba = false
    @State private var finPrueba = Calendar.jade.date(byAdding: .day, value: 14, to: .now) ?? .now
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
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") {
                    guard let m = Money.parse(importe) else { aviso = "No entiendo ese importe. Escríbelo así: 12,99"; return }
                    do { try model.repoSuscripciones()?.crear(nombre: nombre, importe: m, ciclo: ciclo, proximaRenovacion: renovacion, prueba: enPrueba ? finPrueba : nil); model.actualizarPendientes(); model.pedirSync(); dismiss() }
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
                            ForEach(historial.sorted { $0.effectiveFrom > $1.effectiveFrom }) { p in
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
