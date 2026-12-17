import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Inicio: saludo, «Tu día», tarjetas de compra, despensa, tareas y Jade, y la actividad de la casa.
/// Cada persona puede ocultar y reordenar los bloques (Personalizar).
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<HomeTask> { $0.deletedAt == nil && $0.parentId == nil }) private var tareas: [HomeTask]
    @Query(filter: #Predicate<ShoppingList> { $0.deletedAt == nil && $0.statusRaw == "active" }, sort: \ShoppingList.createdAt) private var listas: [ShoppingList]
    @Query(filter: #Predicate<ShoppingItem> { $0.deletedAt == nil && $0.checkedAt == nil }) private var porComprar: [ShoppingItem]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @Query(filter: #Predicate<Pet> { $0.deletedAt == nil }, sort: \Pet.createdAt) private var mascotas: [Pet]
    @Query(filter: #Predicate<PetEvent> { $0.deletedAt == nil }, sort: \PetEvent.occurredAt, order: .reverse) private var eventos: [PetEvent]
    @Query(filter: #Predicate<Room> { $0.deletedAt == nil }, sort: \Room.name) private var estancias: [Room]
    @Query(sort: \ActivityEntry.createdAt, order: .reverse) private var actividad: [ActivityEntry]
    @Query(filter: #Predicate<MealSlot> { $0.deletedAt == nil && $0.enabled }, sort: \MealSlot.position) private var momentos: [MealSlot]
    @Query(filter: #Predicate<MealPlanEntry> { $0.deletedAt == nil }) private var comidas: [MealPlanEntry]
    @Query(filter: #Predicate<Recipe> { $0.deletedAt == nil }) private var recetas: [Recipe]
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }) private var ingredientesReceta: [RecipeIngredient]

    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil && $0.scopeRaw == "personal" }) private var cuentasFin: [FinAccount]
    @Query(filter: #Predicate<FinTransaction> { $0.deletedAt == nil && $0.scopeRaw == "personal" }) private var movsFin: [FinTransaction]
    @Query(filter: #Predicate<FinValuation> { $0.deletedAt == nil && $0.scopeRaw == "personal" }) private var valsFin: [FinValuation]
    @Query(filter: #Predicate<Subscription> { $0.deletedAt == nil && $0.scopeRaw == "personal" }) private var subsFin: [Subscription]
    @State private var creando = false
    @State private var pendiente: CrearRapidoSheet.Eleccion?
    @State private var nuevaTarea = false
    @State private var personalizando = false
    @State private var anadiendoMenu = false
    @State private var avisoMenu: String?

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: JadeSpacing.md) {
                    cabecera
                    estadoSync
                    ForEach(bloques, id: \.0) { _, grupo in grupoView(grupo) }
                    JadeButton("Personalizar Inicio", variant: .secondary) { personalizando = true }
                    NavigationLink { TagsTestView() } label: { pruebaSync }.buttonStyle(.plain)
                }
                .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.lg).padding(.bottom, 120)
            }
            .refreshable { await model.sincronizar() }
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $creando, onDismiss: {
            if pendiente == .tarea { nuevaTarea = true }
            pendiente = nil
        }) { CrearRapidoSheet(eleccion: $pendiente) }
        .sheet(isPresented: $nuevaTarea) { TareaSheet(tarea: nil, estancias: estancias) }
        .sheet(isPresented: $personalizando) { PersonalizarInicioSheet() }
    }

    // MARK: Bloques

    private enum Grupo: Hashable { case uno(BloqueInicio), tarjetas([BloqueInicio]) }

    /// Bloques visibles en el orden elegido; las tarjetas seguidas se agrupan para ir de dos en dos.
    private var bloques: [(Int, Grupo)] {
        var salida: [Grupo] = []
        for b in model.ajustes.homeOrder where !model.ajustes.homeHidden.contains(b) {
            if let m = b.modulo, !model.ajustes.activeModules.contains(m) { continue }
            if b.esTarjeta, case .tarjetas(let previas)? = salida.last { salida[salida.count - 1] = .tarjetas(previas + [b]) }
            else { salida.append(b.esTarjeta ? .tarjetas([b]) : .uno(b)) }
        }
        return salida.enumerated().map { ($0.offset, $0.element) }
    }

    @ViewBuilder private func grupoView(_ g: Grupo) -> some View {
        switch g {
        case .uno(.tuDia): tuDia
        case .uno(.menu): menuDeHoy
        case .uno(.finanzas): bloqueFinanzas
        case .uno(.actividad): bloqueActividad
        case .uno: EmptyView()
        case .tarjetas(let lista):
            // Grid (no LazyVGrid) para que las dos tarjetas de una fila midan lo mismo.
            Grid(horizontalSpacing: JadeSpacing.sm, verticalSpacing: JadeSpacing.sm) {
                ForEach(Array(lista.enumerated()).filter { $0.offset % 2 == 0 }, id: \.element.id) { par in
                    GridRow {
                        tarjeta(par.element)
                        if par.offset + 1 < lista.count { tarjeta(lista[par.offset + 1]) } else { Color.clear }
                    }
                }
            }
        }
    }

    /// Resumen financiero personal. Respeta «Ocultar importes». Nada de esto se comparte: es solo de quien lo ve.
    private var bloqueFinanzas: some View {
        let activas = cuentasFin.filter { !$0.archived }
        let patrimonio = Finanzas.patrimonio(cuentas: activas, movimientos: movsFin, valoraciones: valsFin, hasta: DiaCalendario.texto(.now))
        let resumen = Finanzas.resumen(movimientos: movsFin, mes: Finanzas.mes(.now))
        let proxima = Suscripciones.proximas(subsFin, limite: 1).first
        return NavigationLink(value: RutaFinanzas.personal) {
            JadeCard(fill: JadeColor.dataPanel) {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    HStack { Text("Mis finanzas").font(.jade(.label)); Spacer(); ScopeBadge(.personal) }
                    if activas.isEmpty {
                        Text("Añade tu primera cuenta").font(.jade(.title3))
                    } else {
                        Text("Patrimonio").font(.jade(.footnote)).opacity(0.8)
                        Text(verbatim: model.dinero(patrimonio)).font(.custom(JadeFontFamily.bricolage, size: 36, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit()
                        Text("Este mes: \(model.dinero(resumen.gastos)) gastados").font(.jade(.callout)).monospacedDigit()
                        if let p = proxima { Text("Próxima renovación: \(p.name), \(diaCorto(p.nextRenewal))").font(.jade(.footnote)).opacity(0.8).lineLimit(1) }
                    }
                }
                .foregroundStyle(JadeColor.cream).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var cabecera: some View {
        HStack(spacing: JadeSpacing.sm) {
            AvatarView(name: model.perfil?.nombre ?? "", tint: Color(hexString: yo?.color ?? ""), size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fechaLinea).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                Text("Hola, \(model.perfil?.nombre ?? "")").font(.custom(JadeFontFamily.bricolage, size: 28, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Button { creando = true } label: {
                Image(systemName: "plus").font(.system(size: 18, weight: .heavy)).foregroundStyle(JadeColor.ink)
                    .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    .background(JadeColor.lime, in: Circle())
                    .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 2) }
            }
            .accessibilityLabel("Crear: producto o tarea")
            NavigationLink { SettingsView() } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.text)
                    .frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    .background(JadeColor.surface, in: Circle())
                    .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: 2) }
            }
            .accessibilityLabel("Ajustes")
        }
    }

    private var yo: Miembro? { model.integrantes.first { $0.id.lowercased() == model.yoId?.uuidString.lowercased() } }

    private var fechaLinea: String {
        let d = Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Regional.locale))
        return d.prefix(1).uppercased() + d.dropFirst()
    }

    // MARK: Tu día

    private var deHoy: [HomeTask] { VistasTareas.hoy(tareas) }

    private var tuDia: some View {
        NavigationLink { TasksView() } label: {
            JadeCard(fill: JadeColor.jadeDeep) {
                VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                    HStack(alignment: .bottom, spacing: JadeSpacing.sm) {
                        Text(verbatim: "\(deHoy.count)").font(.custom(JadeFontFamily.bricolage, size: 72, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.lime)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("HOY").font(.jade(.label)).foregroundStyle(JadeColor.lime)
                            Text(deHoy.count == 1 ? "cosa que importa" : "cosas que importan").font(.jade(.title3)).foregroundStyle(JadeColor.cream)
                        }
                        .padding(.bottom, 6)
                    }
                    if deHoy.isEmpty {
                        Text("Nada para hoy. Disfruta.").font(.jade(.callout)).foregroundStyle(JadeColor.cream)
                    }
                    ForEach(deHoy.prefix(3)) { t in
                        HStack(spacing: 10) {
                            Text(verbatim: etiqueta(t)).font(.jade(.label)).foregroundStyle(JadeColor.ink).frame(minWidth: 58, minHeight: 30)
                                .padding(.horizontal, 8).background(t.dueDay.map { $0 < Calendar.jade.startOfDay(for: .now) } == true ? JadeColor.terracotta : JadeColor.lime, in: Capsule())
                            Text(verbatim: t.title).font(.jade(.body)).foregroundStyle(JadeColor.cream).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: t.scope == .personal ? "lock.fill" : "person.2.fill").font(.system(size: 13)).foregroundStyle(JadeColor.cream.opacity(0.8))
                                .accessibilityLabel(t.scope == .personal ? "Privado" : "Compartido")
                        }
                        .padding(.vertical, 6).padding(.horizontal, 6).background(JadeColor.cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                    }
                    if deHoy.count > 3 { Text("y \(deHoy.count - 3) más").font(.jade(.footnote)).foregroundStyle(JadeColor.cream) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func etiqueta(_ t: HomeTask) -> String {
        if let h = t.dueTime { return h }
        return (t.dueDay.map { $0 < Calendar.jade.startOfDay(for: .now) } ?? false) ? String(localized: "Atrasada") : String(localized: "Hoy")
    }

    // MARK: Menú de hoy

    private var hoyTexto: String { DiaCalendario.texto(.now) }

    private func faltanDe(_ e: MealPlanEntry) -> Int {
        guard e.cookedAt == nil, let r = recetas.first(where: { $0.id == e.recipeId }) else { return 0 }
        return ingredientesReceta.filter { $0.recipeId == r.id && !$0.optional }.filter {
            Disponibilidad.de($0, necesita: $0.quantity.map { Escalado.cantidad($0, base: r.servings, comensales: e.servings) }, despensa: despensa).cuentaComoFalta
        }.count
    }

    private var menuDeHoy: some View {
        let deHoy = comidas.filter { $0.date == hoyTexto }
        let faltan = deHoy.reduce(0) { $0 + faltanDe($1) }
        return VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text("Menú de hoy").font(.jade(.title2)).foregroundStyle(JadeColor.text)
            JadeCard {
                VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                    if momentos.isEmpty {
                        NavigationLink { MenuView() } label: {
                            Text("Todavía no habéis planificado el menú. Empieza por aquí.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(momentos) { m in
                        let e = deHoy.first { $0.slotId == m.id }
                        NavigationLink { MenuView() } label: {
                            HStack(spacing: JadeSpacing.sm) {
                                Image(systemName: Self.simbolo(de: m.name)).font(.system(size: 18, weight: .bold)).foregroundStyle(JadeColor.ink)
                                    .frame(width: 44, height: 44).background(e == nil ? JadeColor.surface : JadeColor.sun, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: m.name.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                                    Text(verbatim: e.flatMap { x in recetas.first { $0.id == x.recipeId }?.name ?? x.freeText } ?? String(localized: "Sin planificar")).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if let e { estadoComida(e) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if faltan > 0 {
                        JadeButton(anadiendoMenu ? "Añadiendo…" : "Añadir lo que falta a la compra") { Task { await anadirFaltantesDeHoy() } }.disabled(anadiendoMenu)
                    }
                    if let avisoMenu { Text(verbatim: avisoMenu).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private static func simbolo(de momento: String) -> String {
        switch momento { case "Desayuno": "cup.and.saucer.fill"; case "Comida": "fork.knife"; case "Cena": "moon.stars.fill"; default: "takeoutbag.and.cup.and.straw.fill" }
    }

    @ViewBuilder private func estadoComida(_ e: MealPlanEntry) -> some View {
        let n = faltanDe(e)
        if e.cookedAt != nil {
            Text("Cocinada").font(.jade(.footnote)).padding(.horizontal, 8).padding(.vertical, 2).background(JadeColor.lime, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
        } else if recetas.contains(where: { $0.id == e.recipeId }) {
            Text(n == 0 ? "✓ En casa" : "Faltan \(n)").font(.jade(.footnote)).padding(.horizontal, 8).padding(.vertical, 2)
                .background(n == 0 ? JadeColor.lime : JadeColor.sun, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
        }
    }

    private func anadirFaltantesDeHoy() async {
        anadiendoMenu = true; avisoMenu = nil
        defer { anadiendoMenu = false }
        do {
            let r = try await model.generarCompraDelMenu(desde: .now, hasta: .now)
            avisoMenu = r.cambios == 0 ? String(localized: "La compra ya tenía todo lo que falta.") : String(localized: "Compra actualizada: \(r.cambios) artículos.")
        } catch { avisoMenu = String(localized: "No se ha podido añadir. Inténtalo de nuevo con conexión.") }
    }

    // MARK: Tarjetas

    @ViewBuilder private func tarjeta(_ b: BloqueInicio) -> some View {
        switch b {
        case .compra:
            let lista = listas.first
            let n = lista.map { l in porComprar.filter { $0.listId == l.id }.count } ?? 0
            mosaico("Compra", color: JadeColor.sage, simbolo: "cart", numero: n, detalle: lista.map { String(localized: "en \($0.name)") } ?? String(localized: "Aún no hay lista")) { ShoppingView() }
        case .despensa:
            let agotados = despensa.filter(\.isOut).count
            let caducan = despensa.filter { ($0.expiryDate.map { $0 <= Calendar.jade.date(byAdding: .day, value: 7, to: .now) ?? .now }) ?? false }.count
            mosaico("Despensa", color: JadeColor.sand, simbolo: "cabinet", numero: agotados, detalle: caducan > 0 ? String(localized: "agotados · \(caducan) caducan pronto") : String(localized: "agotados")) { PantryView() }
        case .tareas:
            let semana = VistasTareas.semana(tareas)
            let mias = semana.filter { $0.assigneeId == model.yoId || $0.scope == .personal }.count
            mosaico("Tareas", color: JadeColor.petrol, simbolo: "checklist", numero: semana.count, detalle: String(localized: "esta semana · \(mias) son tuyas")) { TasksView() }
        case .jade: jadeTarjeta
        default: EmptyView()
        }
    }

    private func mosaico<D: View>(_ titulo: LocalizedStringKey, color: Color, simbolo: String, numero: Int, detalle: String, @ViewBuilder destino: () -> D) -> some View {
        NavigationLink(destination: destino) {
            JadeCard(fill: color) {
                VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                    HStack { Text(titulo).font(.jade(.label)); Spacer(); Image(systemName: simbolo).font(.system(size: 18, weight: .semibold)) }
                    Spacer(minLength: 0)
                    Text(verbatim: "\(numero)").font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy))
                    Text(verbatim: detalle).font(.jade(.footnote)).lineLimit(2)
                }
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).frame(minHeight: 112)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var jadeTarjeta: some View {
        let jade = mascotas.first
        let comida = jade.flatMap { j in ResumenMascota.ultima(eventos.filter { $0.petId == j.id }, .fed) }
        return JadeCard(fill: JadeColor.rose) {
            VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                NavigationLink { PetView() } label: {
                    VStack(alignment: .leading, spacing: JadeSpacing.xs) {
                        HStack { Text(verbatim: jade?.name ?? "Jade").font(.jade(.label)); Spacer(); Image(systemName: "pawprint.fill").font(.system(size: 18)) }
                        Text(verbatim: textoComida(comida, hayMascota: jade != nil)).font(.jade(.footnote)).lineLimit(2).frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
                    }
                }
                .buttonStyle(.plain)
                if let jade {
                    Button {
                        _ = try? model.repoMascota()?.registrar(.fed, de: jade)
                        model.actualizarPendientes(); model.pedirSync()
                    } label: {
                        Text("Ha comido").font(.jade(.bodyStrong)).frame(maxWidth: .infinity, minHeight: JadeMetrics.minTapTarget)
                            .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    }
                }
            }
            .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).frame(minHeight: 112)
        }
    }

    private func textoComida(_ e: PetEvent?, hayMascota: Bool) -> String {
        guard hayMascota else { return String(localized: "Añade a tu mascota") }
        guard let e else { return String(localized: "Aún sin registrar") }
        let quien = e.performedBy == model.yoId ? String(localized: "tú") : (model.nombre(de: e.performedBy) ?? "")
        if Calendar.jade.isDateInToday(e.occurredAt) { return String(localized: "Comió a las \(Regional.hora(e.occurredAt)) · \(quien)") }
        return String(localized: "Última comida: ") + Regional.fechaCorta(e.occurredAt)
    }

    // MARK: Actividad y estado

    private var bloqueActividad: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            HStack {
                Text("En casa, últimamente").font(.jade(.title2)).foregroundStyle(JadeColor.text)
                Spacer()
                NavigationLink { ActivityView() } label: { Text("Ver todo").font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget) }
            }
            JadeCard {
                if actividad.isEmpty {
                    Text("Aquí aparecerá lo que hagáis en casa: compras, tareas, cuidados de Jade…").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                        ForEach(actividad.prefix(4)) { FilaActividad(entrada: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var estadoSync: some View {
        if let error = model.ultimoError {
            ErrorState(message: error.message) { model.pedirSync() }
        } else if model.pendientes > 0 {
            HStack(spacing: JadeSpacing.xs) {
                PendingSyncIcon()
                Text("\(model.pendientes) cambios pendientes de enviar").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
        }
    }

    private var pruebaSync: some View {
        JadeCard(fill: JadeColor.surface) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prueba de sincronización").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text)
                    Text("Crea etiquetas y mira cómo aparecen en el otro iPhone.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                Spacer()
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(JadeColor.text)
            }
        }
    }
}

/// Una línea del centro de actividad: inicial de quien lo hizo (con su color), qué hizo y cuándo.
struct FilaActividad: View {
    @Environment(AppModel.self) private var model
    let entrada: ActivityEntry

    var body: some View {
        let autor = model.integrantes.first { entrada.summary.hasPrefix($0.nombre + " ") }
        HStack(spacing: 10) {
            AvatarView(name: autor?.nombre ?? "·", tint: Color(hexString: autor?.color ?? ""), size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entrada.summary).font(.jade(.callout)).foregroundStyle(JadeColor.text)
                Text(verbatim: Regional.fechaCorta(entrada.createdAt) + " · " + Regional.hora(entrada.createdAt)).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
