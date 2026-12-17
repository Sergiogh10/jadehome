import JadeUI
import SwiftUI

/// Área Familia: lo que se comparte a diario. Cada módulo se añade aquí según su fase.
struct FamiliaView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                HStack {
                    Text("Familia").font(.custom(JadeFontFamily.bricolage, size: 34, relativeTo: .largeTitle).weight(.heavy)).foregroundStyle(JadeColor.text)
                    Spacer()
                    ScopeBadge(.family)
                }
                NavigationLink(value: RutaFinanzas.dineroComun) { ficha("Dinero común", detalle: "Aportaciones, fijos de la casa y objetivos", simbolo: "eurosign.circle.fill", color: JadeColor.petrol) }
                    .buttonStyle(.plain)
                enlace("Deseos", detalle: "Lo que os apetece tener y vivir", simbolo: "gift.fill", color: JadeColor.rose) { DeseosView() }
                enlace("Planes", detalle: "Ideas para los dos y «¿Qué hacemos hoy?»", simbolo: "dice.fill", color: JadeColor.sun) { PlanesView() }
                enlace("Compra", detalle: "Listas, supermercados y modo supermercado", simbolo: "cart.fill", color: JadeColor.lime) { ShoppingView() }
                enlace("Despensa", detalle: "Qué hay en casa, caducidades y agotados", simbolo: "cabinet.fill", color: JadeColor.sand) { PantryView() }
                enlace("Recetas", detalle: "Tu recetario con ingredientes y pasos", simbolo: "fork.knife", color: JadeColor.terracotta) { RecipesView() }
                enlace("Menú", detalle: "Qué se come cada día de la semana", simbolo: "calendar", color: JadeColor.petrol) { MenuView() }
                enlace("Tareas", detalle: "Hoy, semana, por persona y por estancia", simbolo: "checklist", color: JadeColor.rose) { TasksView() }
                enlace("Jade", detalle: "Comidas, cuidados, peso y salud", simbolo: "pawprint.fill", color: JadeColor.sun) { PetView() }
            }
            .padding(.horizontal, JadeSpacing.screenMargin)
            .padding(.top, JadeSpacing.xl)
            .padding(.bottom, 110)
        }
        .background(JadeColor.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func enlace<D: View>(_ titulo: LocalizedStringKey, detalle: LocalizedStringKey, simbolo: String, color: Color, @ViewBuilder destino: () -> D) -> some View {
        NavigationLink(destination: destino) { ficha(titulo, detalle: detalle, simbolo: simbolo, color: color) }
        .buttonStyle(.plain)
    }

    private func ficha(_ titulo: LocalizedStringKey, detalle: LocalizedStringKey, simbolo: String, color: Color) -> some View {
        JadeCard {
            HStack(spacing: JadeSpacing.sm) {
                Image(systemName: simbolo).font(.system(size: 22, weight: .bold)).foregroundStyle(JadeColor.ink)
                    .frame(width: 52, height: 52).background(color, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusButton))
                    .overlay { RoundedRectangle(cornerRadius: JadeMetrics.radiusButton).strokeBorder(JadeColor.outline, lineWidth: JadeMetrics.borderWidth) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.jade(.title3)).foregroundStyle(JadeColor.text)
                    Text(detalle).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(JadeColor.textSecondary)
            }
        }
    }
}
