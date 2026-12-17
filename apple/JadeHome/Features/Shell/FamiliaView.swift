import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Portada de Familia: un poco de cada cosa compartida, y desde cada bloque se entra al módulo.
/// Solo lee datos familiares, más los deseos de la otra persona. Las reservas de regalos no se consultan aquí:
/// así quien mire este iPhone no encuentra ninguna pista.
struct FamiliaView: View {
    @Environment(AppModel.self) private var model

    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil && $0.scopeRaw == "family" }, sort: \FinAccount.createdAt) private var cuentas: [FinAccount]
    @Query(filter: #Predicate<FinCategory> { $0.deletedAt == nil && $0.scopeRaw == "family" }, sort: \FinCategory.createdAt) private var categorias: [FinCategory]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil && $0.scopeRaw == "family" }) private var movimientos: [FinTransaction]
    @Query(filter: #Predicate<FamContribution> { $0.deletedAt == nil }) private var aportaciones: [FamContribution]
    @Query(filter: #Predicate<FamLiability> { $0.deletedAt == nil }) private var prestamos: [FamLiability]
    @Query(filter: #Predicate<FamInsurance> { $0.deletedAt == nil }) private var seguros: [FamInsurance]
    @Query(filter: #Predicate<FamUtility> { $0.deletedAt == nil }) private var suministros: [FamUtility]
    @Query(filter: #Predicate<Subscription> { $0.deletedAt == nil && $0.scopeRaw == "family" }) private var suscripciones: [Subscription]
    @Query(filter: #Predicate<Wish> { $0.deletedAt == nil && !$0.obtained }, sort: \Wish.createdAt, order: .reverse) private var deseos: [Wish]
    @Query(filter: #Predicate<WishImage> { $0.deletedAt == nil }) private var fotos: [WishImage]
    @Query(filter: #Predicate<Plan> { $0.deletedAt == nil }, sort: \Plan.createdAt, order: .reverse) private var planes: [Plan]
    @Query(filter: #Predicate<PlanFavorite> { $0.deletedAt == nil }) private var favoritos: [PlanFavorite]
    @Query(filter: #Predicate<HomeTask> { $0.deletedAt == nil && $0.parentId == nil }) private var tareas: [HomeTask]
    @Query(filter: #Predicate<ShoppingList> { $0.deletedAt == nil && $0.statusRaw == "active" }, sort: \ShoppingList.createdAt) private var listas: [ShoppingList]
    @Query(filter: #Predicate<ShoppingItem> { $0.deletedAt == nil && $0.checkedAt == nil }) private var porComprar: [ShoppingItem]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @Query(filter: #Predicate<Pet> { $0.deletedAt == nil }, sort: \Pet.createdAt) private var mascotas: [Pet]
    @Query(filter: #Predicate<PetEvent> { $0.deletedAt == nil }, sort: \PetEvent.occurredAt, order: .reverse) private var eventos: [PetEvent]
    @Query(filter: #Predicate<MealSlot> { $0.deletedAt == nil && $0.enabled }, sort: \MealSlot.position) private var momentos: [MealSlot]
    @Query(filter: #Predicate<MealPlanEntry> { $0.deletedAt == nil }) private var comidas: [MealPlanEntry]
    @Query(filter: #Predicate<Recipe> { $0.deletedAt == nil }) private var recetas: [Recipe]

    @State private var cargado = false
    @State private var nuevaCuenta = false
    @State private var aportando = false
    @State private var anotando = false
    @State private var nuevoDeseo = false
    @State private var viendo: Wish?
    @State private var dado = false
    @State private var nuevoPlan = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    Text("Familia").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ScopeBadge(.family)
                }
                if let error = model.ultimoError { ErrorState(message: error.message) { model.pedirSync() } }
                if !cargado && cuentas.isEmpty && planes.isEmpty && deseos.isEmpty {
                    LoadingState(rows: 3)
                } else {
                    dinero
                    cobros
                    seccionDeseos
                    seccionPlanes
                    hoyEnCasa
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
            model.guardadoLocal()
            cargado = true
        }
        .sheet(isPresented: $nuevaCuenta) { CuentaSheet(ambito: .family) }
        .sheet(isPresented: $aportando) { AportacionSheet(comunes: disponibles) }
        .sheet(isPresented: $anotando) { MovimientoSheet(cuentas: cuentas, categorias: categorias) }
        .sheet(isPresented: $nuevoDeseo) { DeseoSheet() }
        .sheet(item: $viendo) { d in DeseoDetalle(deseo: d) }
        .sheet(isPresented: $dado) { DadoView() }
        .sheet(isPresented: $nuevoPlan) { PlanSheet() }
    }

    // MARK: Dinero común

    private var activas: [FinAccount] { cuentas.filter { !$0.archived } }
    private var disponibles: [FinAccount] { activas.filter { !$0.type.esDeuda } }
    private var hoy: String { DiaCalendario.texto(.now) }
    /// Si se borró su cuenta, la aportación no cuenta.
    private var aportacionesValidas: [FamContribution] { aportaciones.filter { a in cuentas.contains { $0.id == a.toAccountId } } }

    private var dinero: some View {
        let total = disponibles.reduce(Money.zero) { $0 + Finanzas.saldo(de: $1, movimientos: movimientos, aportaciones: aportacionesValidas, hasta: hoy) }
        let ids = model.integrantes.compactMap { UUID(uuidString: $0.id) }
        let delMes = Comun.aportaciones(aportacionesValidas, mes: Finanzas.mes(.now), miembros: ids)
        let suma = delMes.reduce(Money.zero) { $0 + $1.total }
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            NavigationLink(value: RutaFinanzas.dineroComun) {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    HStack { Text("Dinero común").font(.jade(.label)); Spacer(); Image(systemName: "chevron.right") }
                    if disponibles.isEmpty {
                        Text("Añadid la cuenta o el bote que compartís.").font(.jade(.callout))
                    } else {
                        Text(verbatim: model.dinero(total)).font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy))
                            .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                        HStack {
                            Text("Aportado este mes").font(.jade(.callout))
                            Spacer()
                            Text(verbatim: model.dinero(suma)).font(.jade(.callout)).fontWeight(.bold).monospacedDigit()
                        }
                        if suma.cents > 0 {
                            HStack(spacing: JadeSpacing.xs) {
                                ForEach(Array(delMes.enumerated()), id: \.element.id) { i, a in
                                    Text(verbatim: "\(model.nombre(de: a.id) ?? "—") \(model.dinero(a.total))").font(.jade(.footnote)).monospacedDigit()
                                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 32)
                                        .background(i == 0 ? JadeColor.lime : JadeColor.rose, in: Capsule())
                                        .overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                                }
                            }
                        }
                    }
                }
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if disponibles.isEmpty {
                JadeButton("Añadir cuenta común", variant: .secondary) { nuevaCuenta = true }
            } else {
                HStack(spacing: JadeSpacing.xs) {
                    JadeButton("Anotar gasto", variant: .secondary) { anotando = true }
                    JadeButton("Aportar", variant: .secondary) { aportando = true }
                }
            }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.petrol, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    // MARK: Próximos cobros

    private struct Cobro: Identifiable { let id: UUID; let dia: String; let nombre: String; let importe: Money }

    /// Cuotas, seguros y suscripciones comunes con fecha. Los suministros no tienen día de cobro: solo suman al total.
    private var proximos: [Cobro] {
        let cal = Calendar.jade
        let ayer = cal.startOfDay(for: .now).addingTimeInterval(-1)
        var lista: [Cobro] = prestamos.compactMap { p in
            guard let cuenta = activas.first(where: { $0.id == p.accountId }), let inicio = DiaCalendario.fecha(p.startDate),
                  let fecha = cal.nextDate(after: max(ayer, inicio.addingTimeInterval(-1)), matching: DateComponents(day: cal.component(.day, from: inicio)), matchingPolicy: .previousTimePreservingSmallerComponents)
            else { return nil }
            return Cobro(id: p.id, dia: DiaCalendario.texto(fecha), nombre: cuenta.name, importe: p.monthlyPayment)
        }
        lista += seguros.compactMap { s in s.renewalDate.flatMap { $0 >= hoy ? Cobro(id: s.id, dia: $0, nombre: s.provider, importe: s.premium) : nil } }
        lista += Suscripciones.proximas(suscripciones, limite: 3).map { Cobro(id: $0.id, dia: $0.nextRenewal, nombre: $0.name, importe: Money(cents: $0.amountCents)) }
        return Array(lista.sorted { $0.dia < $1.dia }.prefix(3))
    }

    private var cobros: some View {
        let alMes = Comun.fijosAlMes(prestamos: prestamos.filter { p in activas.contains { $0.id == p.accountId } }, suministros: suministros, seguros: seguros)
            + Suscripciones.totalMensual(suscripciones)
        let lista = proximos
        return JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                NavigationLink(value: RutaFinanzas.dineroComun) {
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        HStack {
                            Text("Próximos cobros").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                            Spacer()
                            if alMes.cents > 0 { Text(verbatim: "\(model.dinero(alMes))/mes").font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text) }
                        }
                        if lista.isEmpty {
                            Text("Hipoteca, seguros y suscripciones de casa aparecerán aquí.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                        }
                        ForEach(lista) { c in
                            HStack(spacing: JadeSpacing.sm) {
                                Text(verbatim: diaCorto(c.dia)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary).frame(width: 52, alignment: .leading)
                                Text(verbatim: c.nombre).font(.jade(.body)).foregroundStyle(JadeColor.text).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(verbatim: model.dinero(c.importe)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                NavigationLink(value: RutaFinanzas.suscripciones(.family)) { enlaceTexto("Suscripciones comunes") }.buttonStyle(.plain)
            }
        }
    }

    // MARK: Deseos

    private var pareja: Miembro? { model.integrantes.first { $0.id.lowercased() != model.yoId?.uuidString.lowercased() } }
    private var suyos: [Wish] { Array(deseos.filter { $0.ownerId != model.yoId }.prefix(3)) }

    private var seccionDeseos: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack(spacing: JadeSpacing.md) {
                Text(pareja.map { "Deseos de \($0.nombre)" } ?? "Deseos").font(.jade(.title2)).foregroundStyle(JadeColor.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if pareja != nil { NavigationLink { DeseosView() } label: { enlaceTexto("Ver todos") } }
                NavigationLink { DeseosView(mios: true) } label: { enlaceTexto("Los míos") }
            }
            if suyos.isEmpty {
                JadeCard {
                    VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                        Text(pareja == nil ? "Apunta lo que te apetece: cosas o experiencias." : "Cuando apunte algo, aparecerá aquí.")
                            .font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        JadeButton("Añadir un deseo mío", variant: .secondary) { nuevoDeseo = true }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: JadeSpacing.xs) {
                    ForEach(suyos) { d in miniDeseo(d) }
                    ForEach(suyos.count..<3, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    private func miniDeseo(_ d: Wish) -> some View {
        Button { viendo = d } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).fill(d.type == .product ? JadeColor.sand : JadeColor.petrol)
                    if let f = fotos.first(where: { $0.wishId == d.id }) { FotoDeseo(id: f.attachmentId) }
                    else { Image(systemName: d.type == .product ? "shippingbox.fill" : "sparkles").font(.system(size: 26, weight: .semibold)).foregroundStyle(JadeColor.ink) }
                }
                .frame(height: 80).clipShape(RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                Text(verbatim: d.name).font(.jade(.footnote)).foregroundStyle(JadeColor.text).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .padding(JadeSpacing.xs).frame(maxWidth: .infinity, alignment: .leading)
            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
            .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: Planes

    /// Primero los que os gustan a los dos.
    private var destacados: [Plan] {
        let comunes = Planes.coincidencias(favoritos)
        let pendientes = planes.filter { $0.status == .pending }
        return Array((pendientes.filter { comunes.contains($0.id) } + pendientes.filter { !comunes.contains($0.id) }).prefix(2))
    }

    private var seccionPlanes: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            NavigationLink { PlanesView() } label: {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    HStack { Text("Planes").font(.jade(.title3)); Spacer(); Image(systemName: "chevron.right") }
                    if destacados.isEmpty { Text("Apuntad ideas y dejad que el dado elija.").font(.jade(.callout)) }
                    ForEach(destacados) { p in
                        Label { Text(verbatim: p.title).lineLimit(1) } icon: { Image(systemName: p.category.simbolo) }.font(.jade(.body))
                    }
                }
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            if destacados.isEmpty { JadeButton("Añadir plan", variant: .secondary) { nuevoPlan = true } }
            else { JadeButton("¿Qué hacemos hoy?", variant: .secondary) { dado = true } }
        }
        .padding(JadeSpacing.lg).frame(maxWidth: .infinity, alignment: .leading)
        .background(JadeColor.sun, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
        .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
    }

    // MARK: Hoy en casa

    private var menuHoy: String {
        let deHoy = comidas.filter { $0.date == hoy }
        let platos = momentos.compactMap { m in deHoy.first { $0.slotId == m.id }.flatMap { e in recetas.first { $0.id == e.recipeId }?.name ?? e.freeText } }
        return platos.isEmpty ? String(localized: "Sin planificar") : platos.joined(separator: " · ")
    }

    private var textoTareas: String {
        let n = VistasTareas.hoy(tareas).filter { $0.scope == .family }.count
        return n == 0 ? String(localized: "Nada pendiente") : n == 1 ? String(localized: "1 pendiente") : String(localized: "\(n) pendientes")
    }

    private var textoCompra: String {
        guard let lista = listas.first else { return String(localized: "Aún no hay lista") }
        let n = porComprar.filter { $0.listId == lista.id }.count
        return n == 0 ? String(localized: "Nada apuntado") : n == 1 ? String(localized: "1 cosa") : String(localized: "\(n) cosas")
    }

    private var textoDespensa: String {
        let limite = Calendar.jade.date(byAdding: .day, value: 7, to: .now) ?? .now
        let caducan = despensa.filter { $0.expiryDate.map { $0 <= limite } ?? false }.count
        let agotados = despensa.filter(\.isOut).count
        if caducan > 0 { return caducan == 1 ? String(localized: "1 caduca pronto") : String(localized: "\(caducan) caducan pronto") }
        if agotados > 0 { return agotados == 1 ? String(localized: "1 agotado") : String(localized: "\(agotados) agotados") }
        return String(localized: "Todo en orden")
    }

    private var textoMascota: String {
        guard let jade = mascotas.first else { return String(localized: "Añade a tu mascota") }
        guard let e = ResumenMascota.ultima(eventos.filter { $0.petId == jade.id }, .fed) else { return String(localized: "Sin comidas anotadas") }
        return Calendar.jade.isDateInToday(e.occurredAt) ? String(localized: "Comió a las \(Regional.hora(e.occurredAt))") : String(localized: "Comió el \(Regional.fechaCorta(e.occurredAt))")
    }

    private var hoyEnCasa: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            Text("Hoy en casa").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            Grid(horizontalSpacing: JadeSpacing.sm, verticalSpacing: JadeSpacing.sm) {
                GridRow {
                    mosaico("Menú", menuHoy, simbolo: "calendar", color: JadeColor.petrol) { MenuView() }
                    mosaico("Tareas", textoTareas, simbolo: "checklist", color: JadeColor.rose) { TasksView() }
                }
                GridRow {
                    mosaico("Compra", textoCompra, simbolo: "cart.fill", color: JadeColor.lime) { ShoppingView() }
                    mosaico("Despensa", textoDespensa, simbolo: "cabinet.fill", color: JadeColor.sand) { PantryView() }
                }
                GridRow {
                    mosaico(LocalizedStringKey(mascotas.first?.name ?? "Jade"), textoMascota, simbolo: "pawprint.fill", color: JadeColor.sun) { PetView() }
                    mosaico("Recetas", recetas.count == 1 ? String(localized: "1 guardada") : String(localized: "\(recetas.count) guardadas"), simbolo: "fork.knife", color: JadeColor.terracotta) { RecipesView() }
                }
            }
        }
    }

    private func mosaico<D: View>(_ titulo: LocalizedStringKey, _ detalle: String, simbolo: String, color: Color, @ViewBuilder destino: () -> D) -> some View {
        NavigationLink(destination: destino) {
            JadeCard(fill: color) {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    HStack { Text(titulo).font(.jade(.label)); Spacer(); Image(systemName: simbolo).font(.system(size: 17, weight: .semibold)) }
                    Spacer(minLength: 0)
                    Text(verbatim: detalle).font(.jade(.bodyStrong)).lineLimit(2).multilineTextAlignment(.leading)
                }
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).frame(minHeight: 72)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func enlaceTexto(_ titulo: LocalizedStringKey) -> some View {
        Text(titulo).font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget).contentShape(Rectangle())
    }
}
