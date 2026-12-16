import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Menú semanal (lunes a domingo): un día por tarjeta, con los momentos activos y la disponibilidad según la despensa.
struct MenuView: View {
    @Environment(AppModel.self) private var model
    @Query(filter: #Predicate<MealSlot> { $0.deletedAt == nil }, sort: \MealSlot.position) private var momentos: [MealSlot]
    @Query(filter: #Predicate<MealPlanEntry> { $0.deletedAt == nil }) private var entradas: [MealPlanEntry]
    @Query(filter: #Predicate<Recipe> { $0.deletedAt == nil }) private var recetas: [Recipe]
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }) private var ingredientes: [RecipeIngredient]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @State private var lunes = Semana.lunes(de: .now)
    @State private var eligiendo: Hueco?
    @State private var detalle: MealPlanEntry?
    @State private var ajustando = false
    @State private var cargado = false
    @State private var trabajando = false
    @State private var aviso: String?
    @State private var error: AppError?

    struct Hueco: Identifiable { let dia: Date; let momento: MealSlot; var id: String { "\(DiaCalendario.texto(dia))-\(momento.id)" } }

    private var activos: [MealSlot] { momentos.filter(\.enabled) }
    private var dias: [Date] { Semana.dias(desde: lunes) }
    private var semana: [MealPlanEntry] {
        let a = DiaCalendario.texto(dias.first ?? lunes), b = DiaCalendario.texto(dias.last ?? lunes)
        return entradas.filter { $0.date >= a && $0.date <= b }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                CabeceraModulo(titulo: "Menú", ambito: .family)
                if !cargado {
                    LoadingState(rows: 3)
                } else if momentos.isEmpty {
                    EmptyState(symbol: "calendar", title: "Aún no hay menú", message: "Elige qué se come cada día de lunes a domingo y la lista de la compra se hace sola.", actionTitle: "Empezar el menú") {
                        _ = try? model.repoMenu()?.prepararMomentos(); model.actualizarPendientes(); model.pedirSync()
                    }
                } else {
                    selectorSemana
                    if let error { ErrorBanner(error) }
                    ForEach(dias, id: \.self) { dia in tarjetaDia(dia) }
                    if faltantes > 0 {
                        JadeButton(trabajando ? "Añadiendo…" : (faltantes == 1 ? "Añadir lo que falta a la compra (1)" : "Añadir lo que falta a la compra (\(faltantes))")) { Task { await generarCompra() } }
                            .disabled(trabajando)
                    }
                    JadeButton("Momentos del día", variant: .secondary) { ajustando = true }
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl).padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.sincronizar() }
        .task { try? await Task.sleep(for: .milliseconds(150)); cargado = true }
        .sheet(item: $eligiendo) { h in ElegirComidaSheet(hueco: h, recetas: recetas) }
        .sheet(item: $detalle) { e in ComidaSheet(entrada: e, receta: recetas.first { $0.id == e.recipeId }) }
        .sheet(isPresented: $ajustando) { MomentosSheet(momentos: momentos) }
        .overlay(alignment: .bottom) { if let aviso { JadeToast(LocalizedStringKey(aviso)).padding(.bottom, 100) } }
    }

    private var selectorSemana: some View {
        HStack {
            flecha("chevron.left", "Semana anterior") { mover(-7) }
            Spacer()
            VStack(spacing: 0) {
                Text(verbatim: rango).font(.jade(.title3)).foregroundStyle(JadeColor.text)
                if Semana.lunes(de: .now) != lunes { Button("Ir a esta semana") { lunes = Semana.lunes(de: .now) }.font(.jade(.footnote)).foregroundStyle(JadeColor.jadeDeep) }
            }
            Spacer()
            flecha("chevron.right", "Semana siguiente") { mover(7) }
        }
    }

    private func flecha(_ simbolo: String, _ etiqueta: LocalizedStringKey, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: simbolo).font(.system(size: 16, weight: .bold)).foregroundStyle(JadeColor.ink).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                .background(JadeColor.surface, in: Circle()).overlay { Circle().strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityLabel(etiqueta)
    }

    private func mover(_ d: Int) { lunes = Calendar.jade.date(byAdding: .day, value: d, to: lunes) ?? lunes }

    private var rango: String {
        guard let f = dias.last else { return "" }
        let a = lunes.formatted(.dateTime.day().locale(Locale(identifier: "es_ES")))
        let b = f.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "es_ES")))
        return "\(a) – \(b)"
    }

    /// «Miércoles, 16 dic»: solo la primera letra en mayúscula.
    private static func titulo(_ dia: Date) -> String {
        let t = dia.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "es_ES")))
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    private func tarjetaDia(_ dia: Date) -> some View {
        let hoy = Calendar.jade.isDateInToday(dia)
        return VStack(alignment: .leading, spacing: JadeSpacing.xs) {
            Text(verbatim: Self.titulo(dia))
                .font(.jade(.label)).foregroundStyle(hoy ? JadeColor.jadeDeep : JadeColor.textSecondary)
            ForEach(activos) { m in hueco(dia, m) }
        }
    }

    @ViewBuilder private func hueco(_ dia: Date, _ m: MealSlot) -> some View {
        let fecha = DiaCalendario.texto(dia)
        if let e = semana.first(where: { $0.date == fecha && $0.slotId == m.id }) {
            let r = recetas.first { $0.id == e.recipeId }
            Button { detalle = e } label: { FilaComida(momento: m.name, entrada: e, receta: r, faltan: r.map { faltan($0, e) } ?? 0) }.buttonStyle(.plain)
        } else {
            Button { eligiendo = Hueco(dia: dia, momento: m) } label: {
                HStack {
                    Text(verbatim: m.name.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    Spacer()
                    Label("Añadir", systemImage: "plus").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary)
                }
                .padding(.horizontal, JadeSpacing.sm).frame(minHeight: 56)
                .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusCard).strokeBorder(JadeColor.textSecondary, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
            }
            .accessibilityLabel("Añadir comida el \(dia.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "es_ES")))), \(m.name)")
        }
    }

    private func faltan(_ r: Recipe, _ e: MealPlanEntry) -> Int {
        guard e.cookedAt == nil else { return 0 }
        return ingredientes.filter { $0.recipeId == r.id && !$0.optional }.filter {
            Disponibilidad.de($0, necesita: $0.quantity.map { Escalado.cantidad($0, base: r.servings, comensales: e.servings) }, despensa: despensa).cuentaComoFalta
        }.count
    }

    /// Ingredientes que faltan en toda la semana (cuenta ingredientes de cada comida: es un aviso, no una lista).
    private var faltantes: Int {
        semana.reduce(0) { total, e in recetas.first { $0.id == e.recipeId }.map { total + faltan($0, e) } ?? total }
    }

    private func generarCompra() async {
        trabajando = true; error = nil
        defer { trabajando = false }
        do {
            let r = try await model.generarCompraDelMenu(desde: dias.first ?? lunes, hasta: dias.last ?? lunes)
            aviso = r.cambios == 0 ? String(localized: "La compra ya tenía todo lo que falta") : String(localized: "Compra actualizada: \(r.cambios) artículos")
            Task { try? await Task.sleep(for: .seconds(2.5)); aviso = nil }
        } catch { self.error = AppError.from(error) }
    }
}

private struct FilaComida: View {
    let momento: String
    let entrada: MealPlanEntry
    let receta: Recipe?
    let faltan: Int

    var body: some View {
        JadeCard(fill: entrada.cookedAt != nil ? JadeColor.lime : JadeColor.surface) {
            HStack(spacing: JadeSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: momento.uppercased()).font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    Text(verbatim: receta?.name ?? entrada.freeText ?? String(localized: "Receta borrada")).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.text).multilineTextAlignment(.leading)
                    Text(verbatim: detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                Spacer(minLength: 0)
                if entrada.pendingSync { PendingSyncIcon() }
                etiqueta
            }
        }
    }

    private var detalle: String {
        var p = [String(localized: "\(entrada.servings) pers.")]
        if let m = receta?.totalMinutes { p.append("\(m) min") }
        return p.joined(separator: " · ")
    }

    @ViewBuilder private var etiqueta: some View {
        if entrada.cookedAt != nil {
            Text("Cocinada").font(.jade(.footnote)).padding(.horizontal, 8).padding(.vertical, 2).background(JadeColor.surface, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
        } else if receta != nil {
            Text(faltan == 0 ? "✓ En casa" : "Faltan \(faltan)").font(.jade(.footnote)).padding(.horizontal, 8).padding(.vertical, 2)
                .background(faltan == 0 ? JadeColor.lime : JadeColor.sun, in: Capsule()).overlay { Capsule().strokeBorder(JadeColor.outline, lineWidth: 1.5) }
        }
    }
}
