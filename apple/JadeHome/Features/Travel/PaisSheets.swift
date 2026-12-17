import JadeCore
import JadeUI
import SwiftData
import SwiftUI

struct BuscarPaisSheet: View {
    @Environment(\.dismiss) private var dismiss
    let elegir: (String) -> Void
    @State private var texto = ""

    private var lista: [Pais] {
        let t = texto.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? Paises.todos : Paises.todos.filter { $0.nombre.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
            HStack {
                Text("Elige un país").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                Spacer()
                Button("Cerrar") { dismiss() }.font(.jade(.label)).foregroundStyle(JadeColor.jadeDeep).frame(minHeight: JadeMetrics.minTapTarget)
            }
            JadeTextField("Buscar", text: $texto, capitalization: .words)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(lista) { p in
                        Button { elegir(p.codigo) } label: {
                            HStack {
                                Text(verbatim: p.nombre).font(.jade(.body)).foregroundStyle(JadeColor.text)
                                Spacer()
                                Text(p.continente.texto).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                            }
                            .frame(minHeight: JadeMetrics.minTapTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if lista.isEmpty { Text("Ningún país con ese nombre.").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary).padding(.top, JadeSpacing.lg) }
                }
            }
        }
        .padding(JadeSpacing.screenMargin)
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }
}

private enum Quien: Hashable { case juntos, yo, pareja }

/// Ficha de un país: visita, parche físico y cuánto apetece.
struct PaisSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let codigo: String
    @Query(filter: #Predicate<CountryVisit> { $0.deletedAt == nil }) private var visitas: [CountryVisit]
    @Query(filter: #Predicate<CountryPatch> { $0.deletedAt == nil }) private var parches: [CountryPatch]
    @Query(filter: #Predicate<DreamDestination> { $0.deletedAt == nil }) private var destinos: [DreamDestination]
    @Query(filter: #Predicate<DreamPref> { $0.deletedAt == nil }) private var preferencias: [DreamPref]

    @State private var quien: Quien = .juntos
    @State private var conFecha = false
    @State private var fecha = Date.now
    @State private var confirmandoBorrado = false
    @State private var aviso: LocalizedStringKey?
    @State private var detallando: DreamDestination?
    @State private var desbloqueo: Desbloqueo?

    private var pais: Pais? { Paises.buscar(codigo) }
    private var visita: PaisVisitado? { Pasaporte.visitados(visitas).first { $0.codigo == codigo } }
    private var fisico: PatchPhysical { parches.contains { $0.countryCode == codigo && $0.physical == .have } ? .have : .pending }
    private var destino: DreamDestination? { destinos.first { $0.countryCode == codigo } }
    private var pareja: Miembro? { model.integrantes.first { $0.id.lowercased() != model.yoId?.uuidString.lowercased() } }
    private var parejaId: UUID? { pareja.flatMap { UUID(uuidString: $0.id) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                VStack(spacing: JadeSpacing.xs) {
                    PatchView(codigo: codigo, nombre: pais?.nombre ?? codigo, size: 160, estado: visita != nil ? .desbloqueado : (destino != nil ? .deseado : .pendiente), fisico: fisico == .have)
                    Text(verbatim: pais?.nombre ?? codigo).font(.jade(.title1)).foregroundStyle(JadeColor.text)
                    if let c = pais?.continente { Text(c.texto).font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
                }
                .frame(maxWidth: .infinity)

                JadeCard {
                    VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                        Text(visita == nil ? "¿Habéis estado?" : "Visita").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                        if let pareja {
                            FlowLayout(spacing: JadeSpacing.xs) {
                                Chip("Juntos", activo: quien == .juntos) { quien = .juntos }
                                Chip("Solo yo", activo: quien == .yo) { quien = .yo }
                                Chip("Solo \(pareja.nombre)", activo: quien == .pareja) { quien = .pareja }
                            }
                        }
                        Toggle("Sé cuándo fue", isOn: $conFecha).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                        if conFecha { DatePicker("Primera vez", selection: $fecha, in: ...Date.now, displayedComponents: .date).font(.jade(.body)).foregroundStyle(JadeColor.text) }
                        JadeButton(visita == nil ? "Apuntar visita" : "Guardar cambios") { guardar() }
                        if visita != nil { JadeButton("Quitar visita", variant: .secondary) { confirmandoBorrado = true } }
                    }
                }

                if visita != nil {
                    JadeCard {
                        VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                            Text("Parche de verdad").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                            HStack(spacing: JadeSpacing.xs) {
                                Chip("Cosido", activo: fisico == .have) { ejecutar { try $0.ponerParche(codigo, .have) } }
                                Chip("Falta", activo: fisico == .pending) { ejecutar { try $0.ponerParche(codigo, .pending) } }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if visita?.juntos != true { sueno }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            guard let v = visita else { return }
            quien = v.juntos ? .juntos : (v.personas.first == model.yoId ? .yo : .pareja)
            if let d = DiaCalendario.fecha(v.primeraVez) { conFecha = true; fecha = d }
        }
        .sheet(item: $detallando) { d in DestinoSheet(destino: d) }
        .fullScreenCover(item: $desbloqueo) { d in ParcheDesbloqueadoView(desbloqueo: d) }
        .confirmationDialog("¿Quitar la visita a este país?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Quitar", role: .destructive) { ejecutar { try $0.quitarVisita(codigo) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var sueno: some View {
        let mio = preferencias.first { $0.destinationId == destino?.id && $0.ownerId == model.yoId }?.interest
        let suyo = preferencias.first { $0.destinationId == destino?.id && $0.ownerId == parejaId }?.interest
        return JadeCard {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("¿Os apetece ir?").font(.jade(.title3)).foregroundStyle(JadeColor.text)
                FlowLayout(spacing: JadeSpacing.xs) {
                    ForEach(DreamInterest.allCases, id: \.self) { i in
                        Chip(texto(i), activo: mio == i) {
                            ejecutar { repo in if let destino { try repo.preferir(destino, i) } else { try repo.sonar(codigo, interes: i) } }
                        }
                    }
                }
                if let pareja, let suyo { Text("\(pareja.nombre): \(Text(texto(suyo)))").font(.jade(.callout)).foregroundStyle(JadeColor.textSecondary) }
                if let destino {
                    if let resumen = resumen(destino) { Text(verbatim: resumen).font(.jade(.callout)).foregroundStyle(JadeColor.text) }
                    JadeButton("Añadir detalles", variant: .secondary) { detallando = destino }
                }
                if let destino { JadeButton("Quitar de soñados", variant: .secondary) { ejecutar { try $0.eliminar(destino) } } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func resumen(_ d: DreamDestination) -> String? {
        let epocas = Estacion.allCases.filter(d.seasons.contains).map(\.nombre).joined(separator: ", ")
        let partes = [d.region, epocas.isEmpty ? nil : epocas, d.budget.map { model.dinero($0) }, d.notes].compactMap { $0 }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    private func texto(_ i: DreamInterest) -> LocalizedStringKey {
        switch i { case .love: "Me encanta"; case .like: "Me gusta"; case .maybe: "Quizá" }
    }

    private func guardar() {
        let yo = model.yoId
        let personas: [UUID?] = switch quien { case .juntos: [yo, parejaId]; case .yo: [yo]; case .pareja: [parejaId] }
        let nuevo = visita == nil
        let antes = model.logrosConseguidos()
        ejecutar { try $0.registrar(codigo, personas: personas.compactMap { $0 }, primeraVez: conFecha ? fecha : nil) }
        if nuevo, aviso == nil {
            desbloqueo = Desbloqueo(codigo: codigo, logros: Logro.allCases.filter { model.logrosConseguidos().subtracting(antes).contains($0) })
        }
    }

    private func ejecutar(_ accion: (PasaporteRepository) throws -> Void) {
        guard let repo = model.repoPasaporte() else { return }
        do { try accion(repo); aviso = nil; model.guardadoLocal() } catch { aviso = "No se ha podido guardar." }
    }
}
