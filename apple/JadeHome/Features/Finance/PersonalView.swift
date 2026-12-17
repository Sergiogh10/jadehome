import Charts
import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// «Mis finanzas» (lienzo `FinMobile`): patrimonio, resumen del mes, a dónde se va el dinero, cuentas y últimos movimientos.
/// Todo es personal: solo lo ve su dueño.
struct PersonalView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil && $0.scopeRaw == "personal" }, sort: \FinAccount.createdAt) private var todasCuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil && $0.scopeRaw == "personal" }, sort: \FinCategory.createdAt) private var categorias: [FinCategory]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil && $0.scopeRaw == "personal" }, sort: \FinTransaction.date, order: .reverse) private var movimientos: [FinTransaction]
    @Query(filter: #Predicate<FinValuation> { $0.deletedAt == nil && $0.scopeRaw == "personal" }) private var valoraciones: [FinValuation]
    @State private var cargado = false
    @State private var nuevaCuenta = false
    @State private var anotando = false
    @State private var editando: FinTransaction?

    private var cuentas: [FinAccount] { todasCuentas.filter { !$0.archived } }
    private var mes: String { Finanzas.mes(.now) }
    private var resumen: Finanzas.Resumen { Finanzas.resumen(movimientos: movimientos, mes: mes) }
    private var patrimonio: Money { Finanzas.patrimonio(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones, hasta: DiaCalendario.texto(.now)) }
    private var gastos: [Finanzas.GastoCategoria] { Finanzas.gastoPorCategoria(movimientos: movimientos, categorias: categorias, mes: mes) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                cabecera
                if !cargado && cuentas.isEmpty {
                    LoadingState(rows: 3)
                } else if cuentas.isEmpty {
                    EmptyState(symbol: "building.columns.fill", title: "Aún no hay cuentas", message: "Añade tu cuenta del banco, la cartera o lo que quieras seguir. Solo tú lo verás.", actionTitle: "Añadir una cuenta") { nuevaCuenta = true }
                } else {
                    panelPatrimonio
                    mosaicos
                    if !gastos.isEmpty { enQueSeVa }
                    seccionCuentas
                    PlanSecciones(ambito: .personal, categorias: categorias, movimientos: movimientos)
                    GraficosFinanzas(cuentas: cuentas, movimientos: movimientos, valoraciones: valoraciones)
                    JadeButton("Anotar movimiento") { anotando = true }
                    ultimos
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task {
            // Primero se sincroniza: así no se crean categorías de partida si ya existen en el otro iPhone.
            await model.sincronizar()
            try? model.repoFinanzas()?.prepararCategorias()
            _ = try? model.repoPlanFinanzas()?.aplicarVencidas()
            model.actualizarPendientes(); model.pedirSync()
            cargado = true
        }
        .sheet(isPresented: $nuevaCuenta) { CuentaSheet() }
        .sheet(isPresented: $anotando) { MovimientoSheet(cuentas: todasCuentas, categorias: categorias) }
        .sheet(item: $editando) { m in MovimientoSheet(cuentas: todasCuentas, categorias: categorias, movimiento: m) }
    }

    private var cabecera: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                ScopeBadge(.personal)
                Text("Mis finanzas").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
            }
            Spacer()
            Button { model.ajustes.hideAmounts.toggle() } label: {
                Image(systemName: model.ajustes.hideAmounts ? "eye.slash" : "eye").font(.system(size: 20, weight: .semibold)).foregroundStyle(JadeColor.text)
                    .frame(width: 48, height: 48).background(JadeColor.surface, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
            .accessibilityLabel(model.ajustes.hideAmounts ? "Mostrar importes" : "Ocultar importes")
        }
    }

    private var panelPatrimonio: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Patrimonio neto").font(.jade(.callout)).foregroundStyle(JadeColor.cream.opacity(0.75))
            Text(verbatim: model.dinero(patrimonio)).font(.custom(JadeFontFamily.bricolage, size: 44, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().foregroundStyle(JadeColor.lime).minimumScaleFactor(0.6).lineLimit(1)
            let ahorro = resumen.ahorro
            Text(verbatim: model.ajustes.hideAmounts ? String(localized: "Importes ocultos") : String(localized: "\(ahorro.cents >= 0 ? "↗ +" : "↘ −")\(Money(cents: abs(ahorro.cents)).formatted()) este mes")).font(.jade(.footnote)).foregroundStyle(JadeColor.cream)
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.dataPanel, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }

    private var mosaicos: some View {
        HStack(spacing: JadeSpacing.xs) {
            mosaico("Ingresos", resumen.ingresos, "arrow.down.left", JadeColor.lime, JadeColor.ink)
            mosaico("Gastos", resumen.gastos, "arrow.up.right", JadeColor.rose, JadeColor.ink)
            mosaico("Ahorro real", resumen.ahorro, "equal", JadeColor.jadeDeep, JadeColor.cream)
        }
    }

    private func mosaico(_ titulo: LocalizedStringKey, _ m: Money, _ simbolo: String, _ fondo: Color, _ texto: Color) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: simbolo).font(.system(size: 18, weight: .heavy))
            Spacer(minLength: 0)
            Text(titulo).font(.jade(.footnote)).fontWeight(.bold)
            Text(verbatim: model.dinero(m)).font(.custom(JadeFontFamily.bricolage, size: 19, relativeTo: .title3).weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
        }
        .foregroundStyle(texto).padding(JadeSpacing.sm).frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background(fondo, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }

    private var enQueSeVa: some View {
        let total = max(1, gastos.reduce(Int64(0)) { $0 + $1.total.cents })
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("¿En qué se va?").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                    Chart(gastos) { g in
                        SectorMark(angle: .value("Importe", Double(g.total.cents) / 100), innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(Color(hexString: g.color))
                    }
                    .frame(height: 180)
                    .chartBackground { _ in
                        VStack(spacing: 0) {
                            Text("Este mes").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                            Text(verbatim: model.dinero(Money(cents: gastos.reduce(0) { $0 + $1.total.cents }))).font(.jade(.title3)).monospacedDigit().foregroundStyle(JadeColor.text)
                        }
                    }
                    .accessibilityHidden(true)
                    ForEach(gastos.prefix(6)) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(verbatim: g.nombre).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                                Spacer()
                                Text(verbatim: model.dinero(g.total)).font(.jade(.callout)).monospacedDigit().foregroundStyle(JadeColor.text)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(JadeColor.bg)
                                    Capsule().fill(Color(hexString: g.color)).frame(width: max(8, geo.size.width * CGFloat(g.total.cents) / CGFloat(total)))
                                }
                                .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
                            }
                            .frame(height: 12)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var seccionCuentas: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Cuentas y activos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                Button("Añadir") { nuevaCuenta = true }.font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JadeSpacing.sm) {
                    ForEach(cuentas) { c in
                        NavigationLink(value: RutaFinanzas.cuenta(c)) { tarjetaCuenta(c) }.buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollClipDisabled()
        }
    }

    private func tarjetaCuenta(_ c: FinAccount) -> some View {
        let saldo = Finanzas.valor(de: c, movimientos: movimientos, valoraciones: valoraciones, hasta: DiaCalendario.texto(.now))
        return VStack(alignment: .leading) {
            Text(verbatim: c.type.etiqueta).font(.jade(.label))
            Spacer(minLength: 0)
            Text(verbatim: c.name).font(.jade(.callout)).fontWeight(.semibold).lineLimit(1)
            Text(verbatim: model.dinero(saldo)).font(.custom(JadeFontFamily.bricolage, size: 21, relativeTo: .title3).weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
        }
        .foregroundStyle(c.type.textoSobreFondo).padding(14).frame(width: 168, height: 112, alignment: .leading)
        .background(c.type.fondo, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        .accessibilityElement(children: .combine)
    }

    private var ultimos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Últimos movimientos").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                if movimientos.count > 8 { NavigationLink("Ver todos", value: RutaFinanzas.movimientos(.personal)).font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep) }
            }
            if movimientos.isEmpty {
                Text("Todavía no has anotado ningún gasto ni ingreso.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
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
}

/// Todos los movimientos (o los de una cuenta), agrupados por mes.
struct MovimientosView: View {
    @Environment(AppModel.self) private var model
    let cuenta: FinAccount?
    var ambito: ScopeKind = .personal
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil }) private var cuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil }) private var categorias: [FinCategory]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil }, sort: \FinTransaction.date, order: .reverse) private var todos: [FinTransaction]
    @State private var editando: FinTransaction?

    private var lista: [FinTransaction] {
        guard let cuenta else { return todos.filter { $0.scopeRaw == ambito.rawValue } }
        return todos.filter { $0.accountId == cuenta.id || $0.transferAccountId == cuenta.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Movimientos", ambito: (cuenta?.scope ?? ambito) == .family ? .family : .personal)
                if lista.isEmpty {
                    EmptyState(symbol: "list.bullet.rectangle", title: "Sin movimientos", message: "Cuando anotes gastos e ingresos aparecerán aquí.")
                } else {
                    JadeCard {
                        VStack(spacing: 0) {
                            ForEach(lista) { m in
                                Button { editando = m } label: { FilaMovimiento(movimiento: m, cuentas: cuentas, categorias: categorias, desde: cuenta) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editando) { m in MovimientoSheet(cuentas: cuentas.filter { $0.scopeRaw == m.scopeRaw }, categorias: categorias.filter { $0.scopeRaw == m.scopeRaw }, movimiento: m) }
    }
}

/// Detalle de una cuenta: saldo, sus movimientos y las acciones (ajustar, editar, archivar, borrar).
struct CuentaView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let cuenta: FinAccount
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil }) private var cuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil }) private var categorias: [FinCategory]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil }, sort: \FinTransaction.date, order: .reverse) private var todos: [FinTransaction]
    @Query(filter: #Predicate<FamContribution> { $0.deletedAt == nil }) private var ingresosComunes: [FamContribution]
    @State private var editando: FinTransaction?
    @State private var anotando = false
    @Query(filter: #Predicate<FinValuation> { $0.deletedAt == nil }) private var valoraciones: [FinValuation]
    @State private var ajustando = false
    @State private var valorando = false
    @State private var editandoCuenta = false
    @State private var confirmandoBorrado = false

    private var propios: [FinTransaction] { todos.filter { $0.accountId == cuenta.id || $0.transferAccountId == cuenta.id } }
    private var saldo: Money {
        cuenta.scope == .family
            ? Finanzas.saldo(de: cuenta, movimientos: todos, aportaciones: ingresosComunes, hasta: DiaCalendario.texto(.now))
            : Finanzas.valor(de: cuenta, movimientos: todos, valoraciones: valoraciones, hasta: DiaCalendario.texto(.now))
    }
    private var mismas: [FinAccount] { cuentas.filter { $0.scopeRaw == cuenta.scopeRaw } }
    private var suyas: [FinCategory] { categorias.filter { $0.scopeRaw == cuenta.scopeRaw } }
    private var valorable: Bool { [.investment, .fund, .other_asset].contains(cuenta.type) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: LocalizedStringKey(cuenta.name), ambito: cuenta.scope == .family ? .family : .personal)
                VStack(alignment: .leading, spacing: 4) {
                    Text(cuenta.type.titulo).font(.jade(.label)).foregroundStyle(cuenta.type.textoSobreFondo.opacity(0.8))
                    Text(verbatim: model.dinero(saldo)).font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit().foregroundStyle(cuenta.type.textoSobreFondo)
                    if let e = cuenta.institution { Text(verbatim: e).font(.jade(.footnote)).foregroundStyle(cuenta.type.textoSobreFondo.opacity(0.8)) }
                }
                .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
                .background(cuenta.type.fondo, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
                .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                if !cuenta.archived { JadeButton("Anotar movimiento") { anotando = true } }
                if propios.isEmpty {
                    EmptyState(symbol: "list.bullet.rectangle", title: "Sin movimientos", message: "Los gastos, ingresos y transferencias de esta cuenta aparecerán aquí.")
                } else {
                    JadeCard {
                        VStack(spacing: 0) {
                            ForEach(propios) { m in
                                Button { editando = m } label: { FilaMovimiento(movimiento: m, cuentas: cuentas, categorias: categorias, desde: cuenta) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                if valorable { JadeButton("Actualizar valor", variant: .secondary) { valorando = true } }
                JadeButton("Ajustar saldo", variant: .secondary) { ajustando = true }
                JadeButton("Editar cuenta", variant: .secondary) { editandoCuenta = true }
                JadeButton(cuenta.archived ? "Reactivar cuenta" : "Archivar cuenta", variant: .secondary) { archivar() }
                JadeButton("Borrar cuenta", variant: .secondary) { confirmandoBorrado = true }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editando) { m in MovimientoSheet(cuentas: mismas, categorias: suyas, movimiento: m) }
        .sheet(isPresented: $anotando) { MovimientoSheet(cuentas: mismas, categorias: suyas, cuentaInicial: cuenta) }
        .sheet(isPresented: $valorando) { ValoracionSheet(cuenta: cuenta, valorActual: saldo) }
        .sheet(isPresented: $ajustando) { AjusteSaldoSheet(cuenta: cuenta, saldoActual: saldo) }
        .sheet(isPresented: $editandoCuenta) { CuentaSheet(cuenta: cuenta) }
        .confirmationDialog("¿Borrar «\(cuenta.name)» y todos sus movimientos?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar cuenta", role: .destructive) { borrar() }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("No se puede deshacer. Si solo quieres dejar de verla, archívala.") }
    }

    private func archivar() {
        try? model.repoFinanzas()?.archivar(cuenta, !cuenta.archived)
        model.actualizarPendientes(); model.pedirSync()
        dismiss()
    }

    private func borrar() {
        try? model.repoFinanzas()?.borrar(cuenta: cuenta)
        model.actualizarPendientes(); model.pedirSync()
        dismiss()
    }
}
