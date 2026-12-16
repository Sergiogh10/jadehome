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

    @State private var creando = false
    @State private var pendiente: CrearRapidoSheet.Eleccion?
    @State private var nuevaTarea = false
    @State private var personalizando = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                VStack(alignment: .leading, spacing: JadeSpacing.md) {
                    cabecera
                    estadoSync
                    ForEach(bloques, id: \.0) { _, grupo in grupoView(grupo) }
                    JadeButton("Personalizar Inicio", variant: .secondary) { personalizando = true }
                    NavigationLink { TagsTestView() } label: { pruebaSync }.buttonStyle(.plain)
                }
                .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.lg).padding(.bottom, 170)
            }
            .refreshable { await model.sincronizar() }
            Button { creando = true } label: {
                Image(systemName: "plus").font(.system(size: 26, weight: .heavy)).foregroundStyle(JadeColor.ink)
                    .frame(width: 60, height: 60).background(JadeColor.lime, in: Circle())
                    .overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                    .shadow(color: JadeColor.shadow, radius: 0, x: 0, y: JadeMetrics.shadowOffsetButton)
            }
            .padding(.trailing, JadeSpacing.screenMargin).padding(.bottom, 116)
            .accessibilityLabel("Crear: producto o tarea")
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
        case .uno(.actividad): bloqueActividad
        case .uno: EmptyView()
        case .tarjetas(let lista):
            LazyVGrid(columns: [GridItem(.flexible(), spacing: JadeSpacing.sm), GridItem(.flexible())], spacing: JadeSpacing.sm) {
                ForEach(lista) { tarjeta($0) }
            }
        }
    }

    private var cabecera: some View {
        HStack(spacing: JadeSpacing.sm) {
            AvatarView(name: model.perfil?.nombre ?? "", tint: Color(hexString: yo?.color ?? ""), size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fechaLinea).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                Text("\(saludo), \(model.perfil?.nombre ?? "")").font(.custom(JadeFontFamily.bricolage, size: 28, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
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
        return d.prefix(1).uppercased() + d.dropFirst() + " · " + (model.perfil?.familia ?? "")
    }

    private var saludo: String {
        let hora = Regional.calendar.component(.hour, from: .now)
        return hora < 6 ? String(localized: "Buenas noches") : hora < 13 ? String(localized: "Buenos días") : hora < 21 ? String(localized: "Buenas tardes") : String(localized: "Buenas noches")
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
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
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
            .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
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
