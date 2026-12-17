import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// «Dinero común» (lienzo `FamFinMobile`, sin la liquidación: aquí nadie debe nada a nadie).
/// Todo es familiar y no lee ninguna finanza personal.
struct DineroComunView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil && $0.scopeRaw == "family" }, sort: \FinAccount.createdAt) private var todasCuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil && $0.scopeRaw == "family" }, sort: \FinCategory.createdAt) private var categorias: [FinCategory]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil && $0.scopeRaw == "family" }, sort: \FinTransaction.date, order: .reverse) private var movimientos: [FinTransaction]
    @Query(filter: #Predicate<FamContribution> { $0.deletedAt == nil }, sort: \FamContribution.date, order: .reverse) private var todasAportaciones: [FamContribution]
    @Query(filter: #Predicate<FamLiability> { $0.deletedAt == nil }, sort: \FamLiability.createdAt) private var todosPrestamos: [FamLiability]
    @Query(filter: #Predicate<FamInsurance> { $0.deletedAt == nil }, sort: \FamInsurance.createdAt) private var seguros: [FamInsurance]
    @Query(filter: #Predicate<FamUtility> { $0.deletedAt == nil }, sort: \FamUtility.createdAt) private var suministros: [FamUtility]
    @State private var cargado = false
    @State private var nuevaCuenta = false
    @State private var aportando = false
    @State private var anotando = false
    @State private var editando: FinTransaction?
    @State private var nuevoPrestamo = false
    @State private var nuevoFijo = false
    @State private var seguro: FamInsurance?
    @State private var suministro: FamUtility?
    @State private var borrandoAportacion: FamContribution?
    @State private var borrandoPrestamo: FamLiability?
    @State private var editandoPrestamo: FamLiability?

    private var cuentas: [FinAccount] { todasCuentas.filter { !$0.archived } }
    /// Las cuentas con dinero; los préstamos se enseñan aparte.
    private var disponibles: [FinAccount] { cuentas.filter { !$0.type.esDeuda } }
    /// Si se borró su cuenta, ni la aportación ni el préstamo cuentan.
    private var aportaciones: [FamContribution] { todasAportaciones.filter { a in todasCuentas.contains { $0.id == a.toAccountId } } }
    private var prestamos: [FamLiability] { todosPrestamos.filter { p in cuentas.contains { $0.id == p.accountId } } }
    private var hoy: String { DiaCalendario.texto(.now) }
    private var mes: String { Finanzas.mes(.now) }
    private var miembros: [Miembro] { model.integrantes }

    private func saldo(_ c: FinAccount) -> Money { Finanzas.saldo(de: c, movimientos: movimientos, aportaciones: aportaciones, hasta: hoy) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Dinero común", ambito: .family)
                if !cargado && cuentas.isEmpty {
                    LoadingState(rows: 3)
                } else if disponibles.isEmpty {
                    EmptyState(symbol: "eurosign.circle.fill", title: "Aún no hay cuenta común", message: "Añadid la cuenta o el bote que compartís. La veréis los dos.", actionTitle: "Añadir cuenta común") { nuevaCuenta = true }
                } else {
                    panelComun
                    seccionCuentas
                    seccionFijos
                    ForEach(prestamos) { p in panelPrestamo(p) }
                    PlanSecciones(ambito: .family, categorias: categorias, movimientos: movimientos)
                    JadeButton("Anotar gasto común") { anotando = true }
                    ultimos
                    if !aportaciones.isEmpty { seccionAportaciones }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task {
            await model.sincronizar()
            try? model.repoFinanzas()?.prepararCategorias(ambito: .family)
            _ = try? model.repoPlanFinanzas()?.aplicarVencidas()
            guardado()
            cargado = true
        }
        .sheet(isPresented: $nuevaCuenta) { CuentaSheet(ambito: .family) }
        .sheet(isPresented: $aportando) { AportacionSheet(comunes: disponibles) }
        .sheet(isPresented: $anotando) { MovimientoSheet(cuentas: todasCuentas, categorias: categorias) }
        .sheet(item: $editando) { m in MovimientoSheet(cuentas: todasCuentas, categorias: categorias, movimiento: m) }
        .sheet(isPresented: $nuevoPrestamo) { PrestamoSheet() }
        .sheet(item: $editandoPrestamo) { p in PrestamoSheet(prestamo: p) }
        .sheet(isPresented: $nuevoFijo) { FijoSheet() }
        .sheet(item: $seguro) { s in FijoSheet(seguro: s) }
        .sheet(item: $suministro) { u in FijoSheet(suministro: u) }
        .confirmationDialog("¿Borrar tu aportación?", isPresented: .constant(borrandoAportacion != nil), titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let a = borrandoAportacion { try? model.repoComun()?.eliminar(a); guardado() }; borrandoAportacion = nil }
            Button("Cancelar", role: .cancel) { borrandoAportacion = nil }
        } message: { Text("Si la anotaste desde una cuenta tuya, también se borra allí.") }
        .confirmationDialog("¿Quitar los datos de este préstamo?", isPresented: .constant(borrandoPrestamo != nil), titleVisibility: .visible) {
            Button("Quitar", role: .destructive) { if let p = borrandoPrestamo { try? model.repoComun()?.eliminar(p); guardado() }; borrandoPrestamo = nil }
            Button("Cancelar", role: .cancel) { borrandoPrestamo = nil }
        } message: { Text("La cuenta del préstamo y sus movimientos se quedan.") }
    }

    private func guardado() { model.actualizarPendientes(); model.pedirSync() }

    // MARK: Cuenta común y aportaciones del mes

    private var panelComun: some View {
        let total = disponibles.reduce(Money.zero) { $0 + saldo($1) }
        let ids = miembros.compactMap { UUID(uuidString: $0.id) }
        let delMes = Comun.aportaciones(aportaciones, mes: mes, miembros: ids)
        let suma = delMes.reduce(Money.zero) { $0 + $1.total }
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Cuenta común").font(.jade(.label)).foregroundStyle(JadeColor.ink)
            Text(verbatim: model.dinero(total)).font(.custom(JadeFontFamily.bricolage, size: 44, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(JadeColor.ink)
            HStack {
                Text("Aportaciones de este mes").font(.jade(.callout)).fontWeight(.bold)
                Spacer()
                Text(verbatim: model.dinero(suma)).font(.jade(.callout)).fontWeight(.bold).monospacedDigit()
            }
            .foregroundStyle(JadeColor.ink)
            if suma.cents > 0 {
                VStack(spacing: 4) {
                    ForEach(Array(delMes.enumerated()), id: \.element.id) { i, a in
                        HStack {
                            Text(verbatim: model.nombre(de: a.id) ?? "—").font(.jade(.callout)).fontWeight(.bold)
                            Spacer()
                            Text(verbatim: model.ajustes.hideAmounts ? model.dinero(a.total) : "\(model.dinero(a.total)) · \(a.porcentaje) %").font(.jade(.callout)).monospacedDigit()
                        }
                        .foregroundStyle(JadeColor.ink).padding(.horizontal, JadeSpacing.sm).frame(minHeight: 36)
                        .background(i == 0 ? JadeColor.lime : JadeColor.rose, in: Capsule())
                        .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Text("Se calcula solo con lo que se ingresa aquí. Nunca con vuestras cuentas privadas.").font(.jade(.footnote)).foregroundStyle(JadeColor.ink)
            JadeButton("Aportar", variant: .secondary) { aportando = true }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.petrol, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    private var seccionCuentas: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Cuentas comunes").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Button("Añadir") { nuevaCuenta = true }.font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget)
            }
            JadeCard {
                VStack(spacing: 0) {
                    ForEach(cuentas) { c in
                        NavigationLink { CuentaView(cuenta: c) } label: { fila(c.name, detalle: String(localized: c.type.esDeuda ? "Se debe" : "Saldo"), importe: saldo(c), simbolo: c.icon) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Fijos de la casa

    private var seccionFijos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Fijos de la casa").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Text(verbatim: "\(model.dinero(Comun.fijosAlMes(prestamos: prestamos, suministros: suministros, seguros: seguros)))/mes").font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
            }
            if prestamos.isEmpty && seguros.isEmpty && suministros.isEmpty {
                JadeCard { Text("Luz, agua, internet, seguros, hipoteca… Aquí veréis cuánto cuesta la casa al mes.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                JadeCard {
                    VStack(spacing: 0) {
                        ForEach(prestamos) { p in
                            fila(cuentas.first { $0.id == p.accountId }?.name ?? String(localized: "Préstamo"), detalle: String(localized: "Cuota mensual"), importe: p.monthlyPayment, simbolo: "house")
                        }
                        ForEach(suministros) { u in
                            Button { suministro = u } label: { fila(u.provider, detalle: "\(u.type.titulo) · \(u.cycle.titulo)", importe: u.average, simbolo: u.type.simbolo) }.buttonStyle(.plain)
                        }
                        ForEach(seguros) { s in
                            Button { seguro = s } label: { fila(s.provider, detalle: ["\(s.type.titulo)", s.cycle.titulo, s.renewalDate.map { String(localized: "renueva \(diaCorto($0))") }].compactMap { $0 }.joined(separator: " · "), importe: s.premium, simbolo: "checkmark.shield") }.buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack(spacing: JadeSpacing.xs) {
                JadeButton("Añadir fijo", variant: .secondary) { nuevoFijo = true }
                JadeButton("Añadir préstamo", variant: .secondary) { nuevoPrestamo = true }
            }
        }
    }

    @ViewBuilder private func panelPrestamo(_ p: FamLiability) -> some View {
        if let c = cuentas.first(where: { $0.id == p.accountId }) {
            let e = Comun.estado(p, saldo: saldo(c))
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                Text(verbatim: c.name).font(.jade(.label)).foregroundStyle(JadeColor.lime)
                HStack(alignment: .lastTextBaseline) {
                    Text(verbatim: model.dinero(e.pendiente)).font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .title).weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(JadeColor.lime)
                    Spacer()
                    Text(verbatim: "\(e.amortizado) %").font(.jade(.title2)).foregroundStyle(JadeColor.cream)
                }
                Text(verbatim: [String(localized: "pendiente"), String(localized: "cuota \(model.dinero(p.monthlyPayment))"), (Double(p.interestRateBp) / 100).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_ES"))) + " %", p.lender].compactMap { $0 }.joined(separator: " · "))
                    .font(.jade(.footnote)).foregroundStyle(JadeColor.cream)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().strokeBorder(JadeColor.cream, lineWidth: JadeMetrics.borderWidth)
                        Capsule().fill(JadeColor.lime).frame(width: max(8, geo.size.width * CGFloat(e.amortizado) / 100))
                    }
                }
                .frame(height: 14).accessibilityLabel("Amortizado")
                HStack(spacing: JadeSpacing.lg) {
                    Button("Editar condiciones") { editandoPrestamo = p }
                    Button("Quitar datos del préstamo") { borrandoPrestamo = p }
                }
                .font(.jade(.footnote)).foregroundStyle(JadeColor.cream).frame(minHeight: JadeMetrics.minTapTarget)
            }
            .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
            .background(JadeColor.dataPanel, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
    }

    // MARK: Movimientos y aportaciones

    private var ultimos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Últimos movimientos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                if movimientos.count > 8 { NavigationLink("Ver todos") { MovimientosView(cuenta: nil, ambito: .family) }.font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep) }
            }
            if movimientos.isEmpty {
                Text("Todavía no hay gastos comunes anotados.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
            } else {
                JadeCard {
                    VStack(spacing: 0) {
                        ForEach(movimientos.prefix(8)) { m in
                            Button { editando = m } label: { FilaMovimiento(movimiento: m, cuentas: todasCuentas, categorias: categorias) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var seccionAportaciones: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Aportaciones").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            JadeCard {
                VStack(spacing: 0) {
                    ForEach(aportaciones.prefix(8)) { a in
                        let f = fila(model.nombre(de: a.ownerId) ?? "—", detalle: [diaCorto(a.date), a.notes].compactMap { $0 }.joined(separator: " · "), importe: a.amount, simbolo: "arrow.down.to.line")
                        if a.ownerId == model.yoId {
                            Button { borrandoAportacion = a } label: { f }.buttonStyle(.plain).accessibilityHint("Borrar")
                        } else { f }
                    }
                }
            }
        }
    }

    private func fila(_ titulo: String, detalle: String, importe: Money, simbolo: String) -> some View {
        HStack(spacing: JadeSpacing.sm) {
            Image(systemName: simbolo).font(.system(size: 16, weight: .bold)).foregroundStyle(JadeColor.ink)
                .frame(width: 40, height: 40).background(JadeColor.sand, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: titulo).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text(verbatim: model.dinero(importe)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
        }
        .frame(minHeight: JadeMetrics.minTapTarget + 8)
        .accessibilityElement(children: .combine)
    }
}
