import JadeCore
import JadeUI
import SwiftData
import SwiftUI

/// Lo que se acaba de conseguir al apuntar un país nuevo.
struct Desbloqueo: Identifiable {
    var id: String { codigo }
    let codigo: String
    let logros: [Logro]
}

extension AppModel {
    @MainActor func logrosConseguidos() -> Set<Logro> {
        let ctx = container.mainContext
        let visitas = (try? ctx.fetch(FetchDescriptor<CountryVisit>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        let marcados = (try? ctx.fetch(FetchDescriptor<AchievementUnlock>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        return Set(Pasaporte.logros(Pasaporte.visitados(visitas), marcados: marcados).filter(\.conseguido).map(\.logro))
    }
}

/// Celebración de un parche nuevo (lienzo `PatchUnlock`). Sin movimiento si está activado «Reducir movimiento».
struct ParcheDesbloqueadoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    let desbloqueo: Desbloqueo
    @State private var abierto = false
    @State private var cosido = false

    private var nombre: String { Paises.buscar(desbloqueo.codigo)?.nombre ?? desbloqueo.codigo }

    var body: some View {
        ZStack {
            JadeColor.ink.ignoresSafeArea()
            Rayos().fill(JadeColor.lime.opacity(0.08)).ignoresSafeArea()
                .scaleEffect(abierto ? 1 : 0.2).opacity(abierto ? 1 : 0).rotationEffect(.degrees(abierto ? 12 : -20))
                .accessibilityHidden(true)
            ScrollView {
                VStack(spacing: JadeSpacing.md) {
                    Text("PARCHE NUEVO").font(.jade(.label)).foregroundStyle(JadeColor.lime)
                    PatchView(codigo: desbloqueo.codigo, nombre: nombre, size: 224, estado: .desbloqueado, fisico: cosido)
                        .rotationEffect(.degrees(abierto ? -6 : -40)).scaleEffect(abierto ? 1 : 0.3)
                        .frame(height: 260)
                    Text(cosido ? "¡\(nombre), cosido!" : "¡\(nombre), desbloqueado!")
                        .font(.custom(JadeFontFamily.bricolage, size: 40, relativeTo: .largeTitle).weight(.heavy))
                        .foregroundStyle(JadeColor.cream).multilineTextAlignment(.center)
                    Text("Ya vive en vuestra vitrina.").font(.jade(.body)).foregroundStyle(JadeColor.cream)
                    ForEach(desbloqueo.logros, id: \.self) { logro in
                        HStack(spacing: JadeSpacing.sm) {
                            Image(systemName: logro.texto.simbolo).font(.system(size: 22, weight: .bold))
                                .frame(width: 48, height: 48).background(JadeColor.cream, in: Circle())
                            VStack(alignment: .leading) {
                                Text("LOGRO DESBLOQUEADO").font(.jade(.label))
                                Text(logro.texto.nombre).font(.jade(.title3))
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(JadeColor.ink).padding(JadeSpacing.sm)
                        .background(JadeColor.sun, in: RoundedRectangle(cornerRadius: JadeMetrics.radiusLarge))
                        .accessibilityElement(children: .combine)
                    }
                    JadeButton("Ver en el pasaporte") { dismiss() }.padding(.top, JadeSpacing.lg)
                    if !cosido { JadeButton("Ya tenemos el parche físico", variant: .secondary) { coser() } }
                }
                .padding(JadeSpacing.screenMargin).padding(.top, JadeSpacing.xl)
            }
        }
        .sensoryFeedback(.success, trigger: abierto)
        .onAppear {
            if sinMovimiento { abierto = true } else { withAnimation(.spring(response: 0.7, dampingFraction: 0.6).delay(0.15)) { abierto = true } }
        }
    }

    private func coser() {
        guard let repo = model.repoPasaporte() else { return }
        if (try? repo.ponerParche(desbloqueo.codigo, .have)) != nil { cosido = true; model.guardadoLocal() }
    }
}

/// Haces de luz desde el centro del parche.
private struct Rayos: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.height * 0.34)
        let largo = max(r.width, r.height)
        for i in 0..<16 {
            let a = Double(i) * .pi / 8
            p.move(to: c)
            for d in [a - 0.07, a + 0.07] { p.addLine(to: CGPoint(x: c.x + largo * cos(d), y: c.y + largo * sin(d))) }
            p.closeSubpath()
        }
        return p
    }
}
