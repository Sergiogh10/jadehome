import JadeCore
import JadeUI
import SwiftData
import SwiftUI

private func paraEditar(_ m: Money) -> String { m.formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "") }
@MainActor private let avisoImporte: LocalizedStringKey = "No entiendo ese importe. Escríbelo así: 1.234,50"

/// Crear o editar un viaje.
struct ViajeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var viaje: Trip?
    @State private var titulo = ""
    @State private var paises: [String] = []
    @State private var presupuesto = ""
    @State private var conFechas = false
    @State private var salida = Date.now
    @State private var vuelta = Date.now
    @State private var buscando = false
    @State private var confirmando = false
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(viaje == nil ? "Nuevo viaje" : "Editar viaje").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Nombre del viaje", text: $titulo, capitalization: .sentences)
                Text("Países").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) {
                    ForEach(paises, id: \.self) { c in Chip("\(Paises.buscar(c)?.nombre ?? c) ✕", activo: true) { paises.removeAll { $0 == c } } }
                    Chip("Añadir país", activo: false) { buscando = true }
                }
                Toggle("Con fechas", isOn: $conFechas).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if conFechas {
                    DatePicker("Salida", selection: $salida, displayedComponents: .date).font(.jade(.body)).foregroundStyle(JadeColor.text)
                    DatePicker("Vuelta", selection: $vuelta, in: salida..., displayedComponents: .date).font(.jade(.body)).foregroundStyle(JadeColor.text)
                }
                JadeTextField("Presupuesto (opcional)", text: $presupuesto, keyboard: .decimalPad)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if viaje != nil { JadeButton("Borrar viaje", variant: .secondary) { confirmando = true } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .sheet(isPresented: $buscando) { BuscarPaisSheet { c in if !paises.contains(c) { paises.append(c) }; buscando = false } }
        .confirmationDialog("¿Borrar el viaje con sus reservas, itinerario y equipaje?", isPresented: $confirmando, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { if let v = viaje { try? model.repoViajes()?.eliminar(v); model.guardadoLocal() }; dismiss() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear {
            guard let v = viaje else { return }
            titulo = v.title; paises = v.countries
            presupuesto = v.budget.map(paraEditar) ?? ""
            if let a = DiaCalendario.fecha(v.startDate) { conFechas = true; salida = a; vuelta = DiaCalendario.fecha(v.endDate) ?? a }
        }
    }

    private func guardar() {
        var importe: Money?
        if !presupuesto.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(presupuesto), m.cents >= 0 else { aviso = avisoImporte; return }
            importe = m
        }
        guard let repo = model.repoViajes(), let yo = model.yoId else { return }
        let todos = model.integrantes.compactMap { UUID(uuidString: $0.id) }
        let personas = viaje?.participants ?? (todos.isEmpty ? [yo] : todos)
        do {
            let v: Trip
            if let viaje {
                try repo.editar(viaje, titulo: titulo, paises: paises, personas: personas, salida: conFechas ? salida : nil, vuelta: conFechas ? max(salida, vuelta) : nil)
                v = viaje
            } else {
                v = try repo.crear(titulo: titulo, paises: paises, personas: personas, salida: conFechas ? salida : nil, vuelta: conFechas ? max(salida, vuelta) : nil)
            }
            v.budgetCents = importe?.cents
            try repo.guardar(v)
            model.guardadoLocal()
            dismiss()
        } catch ErrorViaje.nombreVacio { aviso = "Ponle un nombre al viaje." }
        catch { aviso = "No se ha podido guardar." }
    }
}

struct ReservaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let viaje: Trip
    let reserva: Booking?
    @State private var tipo: BookingType = .flight
    @State private var proveedor = ""
    @State private var localizador = ""
    @State private var origen = ""
    @State private var destino = ""
    @State private var coste = ""
    @State private var conHora = false
    @State private var cuando = Date.now
    @State private var pagada = false
    @State private var confirmada = false
    @State private var aviso: LocalizedStringKey?

    private var esTrayecto: Bool { [.flight, .train, .ferry, .transfer, .car].contains(tipo) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(reserva == nil ? "Nueva reserva" : "Editar reserva").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(BookingType.allCases, id: \.self) { t in Chip(LocalizedStringKey(t.texto), activo: tipo == t) { tipo = t } } }
                JadeTextField("Compañía o nombre", text: $proveedor, capitalization: .words)
                JadeTextField("Localizador (opcional)", text: $localizador, capitalization: .characters)
                if esTrayecto {
                    JadeTextField("Desde", text: $origen, capitalization: .words)
                    JadeTextField("Hasta", text: $destino, capitalization: .words)
                }
                Toggle("Con día y hora", isOn: $conHora).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if conHora { DatePicker("Cuándo (hora del lugar)", selection: $cuando).font(.jade(.body)).foregroundStyle(JadeColor.text) }
                JadeTextField("Precio (opcional)", text: $coste, keyboard: .decimalPad)
                Toggle("Pagada", isOn: $pagada).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                Toggle("Confirmada", isOn: $confirmada).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if let reserva { JadeButton("Borrar reserva", variant: .secondary) { try? model.repoViajes()?.quitar(reserva); model.guardadoLocal(); dismiss() } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            if let inicio = DiaCalendario.fecha(viaje.startDate) { cuando = inicio }
            guard let r = reserva else { return }
            tipo = r.type; proveedor = r.provider; localizador = r.locator ?? ""; origen = r.fromPlace ?? ""; destino = r.toPlace ?? ""
            coste = r.costCents.map { paraEditar(Money(cents: $0)) } ?? ""; pagada = r.paid; confirmada = r.confirmed
            if let s = r.startsAt, let d = DiaCalendario.fecha(String(s.prefix(10))) {
                let h = s.suffix(5).split(separator: ":").compactMap { Int($0) }
                conHora = true
                cuando = h.count == 2 ? Calendar.jade.date(bySettingHour: h[0], minute: h[1], second: 0, of: d) ?? d : d
            }
        }
    }

    private func guardar() {
        var importe: Money?
        if !coste.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let m = Money.parse(coste), m.cents >= 0 else { aviso = avisoImporte; return }
            importe = m
        }
        let hora = Calendar.jade.dateComponents([.hour, .minute], from: cuando)
        let momento = conHora ? String(format: "%@T%02d:%02d", DiaCalendario.texto(cuando), hora.hour ?? 0, hora.minute ?? 0) : nil
        do {
            try model.repoViajes()?.guardarReserva(reserva, viaje: viaje.id, tipo: tipo, proveedor: proveedor, localizador: localizador, cuando: momento,
                                                   origen: esTrayecto ? origen : "", destino: esTrayecto ? destino : "", coste: importe, pagada: pagada, confirmada: confirmada)
            model.guardadoLocal()
            dismiss()
        } catch { aviso = "Escribe la compañía o el nombre." }
    }
}

struct ParadaSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let viaje: Trip
    @State private var titulo = ""
    @State private var lugar = ""
    @State private var dia = Date.now
    @State private var conHora = false
    @State private var hora = Date.now
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Nueva parada").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Qué vais a hacer", text: $titulo, capitalization: .sentences)
                JadeTextField("Dónde (opcional)", text: $lugar, capitalization: .words)
                DatePicker("Día", selection: $dia, displayedComponents: .date).font(.jade(.body)).foregroundStyle(JadeColor.text)
                Toggle("A una hora", isOn: $conHora).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                if conHora { DatePicker("Hora", selection: $hora, displayedComponents: .hourAndMinute).font(.jade(.body)).foregroundStyle(JadeColor.text) }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") {
                    let c = Calendar.jade.dateComponents([.hour, .minute], from: hora)
                    do {
                        try model.repoViajes()?.anadirParada(a: viaje.id, titulo: titulo, dia: dia, hora: conHora ? String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) : nil, lugar: lugar)
                        model.guardadoLocal()
                        dismiss()
                    } catch { aviso = "Escribe qué vais a hacer." }
                }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear { if let inicio = DiaCalendario.fecha(viaje.startDate) { dia = inicio } }
    }
}

struct VincularGastoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let viaje: Trip
    let gastos: [FinTransaction]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.sm) {
                Text("Gastos comunes").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if gastos.isEmpty {
                    EmptyState(symbol: "eurosign.circle", title: "Nada que añadir", message: "Anotad primero el gasto en Dinero común.")
                }
                ForEach(gastos.prefix(60)) { g in
                    Button {
                        try? model.repoViajes()?.enlazarGasto(g, a: viaje.id)
                        model.guardadoLocal()
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: g.details ?? String(localized: "Gasto")).font(.jade(.body)).foregroundStyle(JadeColor.text)
                                Text(verbatim: g.day.map(Regional.fechaCorta) ?? g.date).font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                            }
                            Spacer()
                            Text(verbatim: model.dinero(g.amount)).font(.jade(.bodyStrong)).monospacedDigit().foregroundStyle(JadeColor.text)
                        }
                        .frame(minHeight: JadeMetrics.minTapTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                JadeButton("Cerrar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
    }
}
