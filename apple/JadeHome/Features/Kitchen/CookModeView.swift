import JadeCore
import JadeUI
import SwiftData
import SwiftUI
import UIKit

/// Modo cocina (lienzo «Modo cocina»): un paso por pantalla, botones grandes, temporizadores y pantalla siempre encendida.
struct CookModeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let receta: Recipe
    let entrada: MealPlanEntry?
    @Query(filter: #Predicate<RecipeIngredient> { $0.deletedAt == nil }, sort: \RecipeIngredient.position) private var todosIngredientes: [RecipeIngredient]
    @Query(filter: #Predicate<RecipeStep> { $0.deletedAt == nil }, sort: \RecipeStep.position) private var todosPasos: [RecipeStep]
    @Query(filter: #Predicate<PantryItem> { $0.deletedAt == nil }) private var despensa: [PantryItem]
    @Query(filter: #Predicate<Product> { $0.deletedAt == nil }) private var productos: [Product]
    @State private var paso = 0
    @State private var comensales = 2
    @State private var temporizadores = CookTimers()
    @State private var descontando = false
    @State private var confirmarSalida = false

    private var pasos: [RecipeStep] { todosPasos.filter { $0.recipeId == receta.id } }
    private var ingredientes: [RecipeIngredient] { todosIngredientes.filter { $0.recipeId == receta.id } }
    private var ultimo: Bool { paso >= pasos.count - 1 }

    var body: some View {
        ZStack {
            JadeColor.jadeDeep.ignoresSafeArea()
            VStack(spacing: JadeSpacing.sm) {
                cabecera
                if pasos.isEmpty {
                    sinPasos
                } else {
                    comensalesFila
                    progreso
                    tarjeta
                    navegacion
                }
            }
            .padding(.horizontal, JadeSpacing.screenMargin).padding(.top, JadeSpacing.sm).padding(.bottom, JadeSpacing.md)
        }
        .foregroundStyle(JadeColor.cream)
        .onAppear { comensales = entrada?.servings ?? receta.servings; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; temporizadores.pararTodos() }
        .confirmationDialog("¿Salir del modo cocina?", isPresented: $confirmarSalida, titleVisibility: .visible) {
            Button("Salir", role: .destructive) { dismiss() }
            Button("Seguir cocinando", role: .cancel) {}
        } message: { Text("Se pararán los temporizadores.") }
        .sheet(isPresented: $descontando) {
            if let entrada {
                DescontarSheet(entrada: entrada, titulo: receta.name, lineas: propuesta) { dismiss() }
            }
        }
    }

    private var cabecera: some View {
        HStack(spacing: JadeSpacing.sm) {
            Button { temporizadores.fines.isEmpty ? dismiss() : (confirmarSalida = true) } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .heavy)).frame(width: JadeMetrics.minTapTarget, height: JadeMetrics.minTapTarget)
                    .overlay { Circle().strokeBorder(JadeColor.cream, lineWidth: JadeMetrics.borderWidth) }
            }
            .accessibilityLabel("Salir del modo cocina")
            VStack(alignment: .leading, spacing: 0) {
                Text("MODO COCINA · PANTALLA SIEMPRE ENCENDIDA").font(.jade(.footnote)).tracking(1).foregroundStyle(JadeColor.lime).lineLimit(1).minimumScaleFactor(0.6)
                Text(verbatim: receta.name).font(.custom(JadeFontFamily.bricolage, size: 20, relativeTo: .title3).weight(.heavy)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var comensalesFila: some View {
        HStack {
            Text("Comensales").font(.jade(.bodyStrong))
            Spacer()
            HStack(spacing: 4) {
                boton("−", "Menos comensales", fondo: JadeColor.surface) { comensales = max(1, comensales - 1) }
                Text("\(comensales)").font(.custom(JadeFontFamily.bricolage, size: 26, relativeTo: .title).weight(.heavy)).frame(minWidth: 44).monospacedDigit()
                boton("+", "Más comensales", fondo: JadeColor.lime) { comensales = min(20, comensales + 1) }
            }
        }
        .padding(.leading, 16).padding(8).background(JadeColor.cream.opacity(0.1), in: RoundedRectangle(cornerRadius: 18))
    }

    private func boton(_ t: String, _ etiqueta: LocalizedStringKey, fondo: Color, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(verbatim: t).font(.system(size: 22, weight: .heavy)).foregroundStyle(JadeColor.ink).frame(width: 44, height: 44)
                .background(fondo, in: RoundedRectangle(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
        }
        .accessibilityLabel(etiqueta)
    }

    private var progreso: some View {
        HStack(spacing: 6) {
            ForEach(pasos.indices, id: \.self) { i in
                Capsule().fill(i <= paso ? JadeColor.lime : .clear).frame(height: 10).overlay { Capsule().strokeBorder(JadeColor.lime, lineWidth: 2) }
            }
        }
        .accessibilityElement().accessibilityLabel("Paso \(paso + 1) de \(pasos.count)")
    }

    private var tarjeta: some View {
        let p = pasos[min(paso, pasos.count - 1)]
        let usados = IngredientesDelPaso.de(p.text, ingredientes: ingredientes)
        return VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(paso + 1)").font(.custom(JadeFontFamily.bricolage, size: 64, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.jadeDeep)
                Text("de \(pasos.count)").font(.jade(.bodyStrong)).foregroundStyle(JadeColor.textSecondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                    Text(verbatim: p.text).font(.custom(JadeFontFamily.bricolage, size: 26, relativeTo: .title).weight(.bold)).foregroundStyle(JadeColor.text).fixedSize(horizontal: false, vertical: true)
                    if !usados.isEmpty {
                        FlowChips(textos: usados.map { i in [Escalado.etiqueta(i, base: receta.servings, comensales: comensales), i.name].filter { !$0.isEmpty }.joined(separator: " · ") })
                    }
                }
            }
            Spacer(minLength: 0)
            if let s = p.timerSeconds { temporizador(paso: paso, segundos: s) }
            if ultimo {
                Text(entrada == nil ? "Al terminar no se descontará nada de la despensa porque esta comida no está en el menú." : "Al terminar te propondremos descontar de la despensa lo que has usado. Podrás corregir cantidades.")
                    .font(.jade(.footnote)).foregroundStyle(JadeColor.text).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(JadeColor.outline, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
            }
        }
        .padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // La sombra dura va solo en el fondo: aplicada a todo el contenido duplicaría los textos.
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 28).fill(JadeColor.outline).offset(y: 6)
                RoundedRectangle(cornerRadius: 28).fill(JadeColor.surface)
                RoundedRectangle(cornerRadius: 28).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth)
            }
        }
        .padding(.bottom, 6)
    }

    /// Botón grande: inicia la cuenta atrás; mientras corre muestra el tiempo y al tocarlo se para; al acabar avisa.
    private func temporizador(paso n: Int, segundos: Int) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let resto = temporizadores.segundosRestantes(n, ahora: ctx.date)
            let acabado = resto == 0
            Button {
                if resto == nil { temporizadores.iniciar(paso: n, segundos: segundos, receta: receta.name) } else { temporizadores.parar(paso: n) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: acabado ? "bell.fill" : "timer").font(.system(size: 24, weight: .bold))
                    Text(verbatim: acabado ? String(localized: "¡Tiempo!") : resto.map(Self.mmss) ?? String(localized: "Temporizador \(Self.mmss(segundos))"))
                        .font(.custom(JadeFontFamily.bricolage, size: 24, relativeTo: .title2).weight(.heavy)).monospacedDigit()
                }
                .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, minHeight: 64)
                .background(acabado ? JadeColor.terracotta : JadeColor.sun, in: RoundedRectangle(cornerRadius: 20))
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
            .sensoryFeedback(.success, trigger: acabado)
            .accessibilityHint(resto == nil ? "Inicia el temporizador" : "Detiene el temporizador")
        }
    }

    static func mmss(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    private var navegacion: some View {
        HStack(spacing: 10) {
            Button { paso = max(0, paso - 1) } label: {
                Image(systemName: "arrow.left").font(.system(size: 26, weight: .heavy)).foregroundStyle(JadeColor.ink).frame(width: 72, height: 72)
                    .background(JadeColor.surface, in: RoundedRectangle(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
            .accessibilityLabel("Paso anterior").disabled(paso == 0).opacity(paso == 0 ? 0.5 : 1)
            Button(action: siguiente) {
                Text(ultimo ? (entrada == nil ? "¡Listo!" : "¡Listo! Descontar") : "Siguiente paso").font(.custom(JadeFontFamily.bricolage, size: 22, relativeTo: .title2).weight(.heavy))
                    .foregroundStyle(JadeColor.ink).frame(maxWidth: .infinity, minHeight: 72)
                    .background(JadeColor.lime, in: RoundedRectangle(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
        }
    }

    private func siguiente() {
        if !ultimo { paso += 1; return }
        if entrada == nil { dismiss() } else { descontando = true }
    }

    private var propuesta: [LineaConsumo] {
        PropuestaCocinado.lineas(receta: receta, ingredientes: ingredientes, comensales: comensales, despensa: despensa, productos: productos)
    }

    private var sinPasos: some View {
        VStack(spacing: JadeSpacing.sm) {
            Spacer()
            Text("Esta receta aún no tiene pasos").font(.jade(.title2))
            Text("Añádelos desde «Editar receta» para cocinar paso a paso.").font(.jade(.callout)).multilineTextAlignment(.center)
            Spacer()
        }
    }
}

/// Píldoras que saltan de línea (ingredientes de un paso).
private struct FlowChips: View {
    let textos: [String]
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(textos, id: \.self) { t in
                Text(verbatim: t).font(.jade(.bodyStrong)).foregroundStyle(JadeColor.ink).padding(.horizontal, 12).padding(.vertical, 8)
                    .background(JadeColor.sage, in: RoundedRectangle(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, alto: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > ancho, x > 0 { x = 0; y += alto + spacing; alto = 0 }
            x += t.width + spacing; alto = max(alto, t.height)
        }
        return CGSize(width: ancho, height: y + alto)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, alto: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x + t.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += alto + spacing; alto = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(t))
            x += t.width + spacing; alto = max(alto, t.height)
        }
    }
}
