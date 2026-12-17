import JadeCore
import JadeUI
import SwiftData
import SwiftUI

extension AppModel {
    @MainActor func repoComun() -> ComunRepository? {
        guard let id = yoId else { return nil }
        return ComunRepository(context: container.mainContext, currentUserId: id)
    }
}

extension FixedCycle {
    var titulo: String {
        switch self {
        case .monthly: String(localized: "Mensual"); case .bimonthly: String(localized: "Bimestral")
        case .quarterly: String(localized: "Trimestral"); case .yearly: String(localized: "Anual")
        }
    }
}

extension InsuranceType {
    var titulo: String {
        switch self {
        case .home: String(localized: "Hogar"); case .life: String(localized: "Vida"); case .car: String(localized: "Coche"); case .health: String(localized: "Salud")
        case .pet: String(localized: "Mascota"); case .travel: String(localized: "Viaje"); case .other: String(localized: "Otro seguro")
        }
    }
}

extension UtilityType {
    var titulo: String {
        switch self {
        case .electricity: String(localized: "Luz"); case .water: String(localized: "Agua"); case .gas: String(localized: "Gas"); case .internet: String(localized: "Internet")
        case .phone: String(localized: "Móviles"); case .community: String(localized: "Comunidad"); case .other: String(localized: "Otro suministro")
        }
    }
    var simbolo: String {
        switch self {
        case .electricity: "bolt.fill"; case .water: "drop.fill"; case .gas: "flame.fill"; case .internet: "wifi"
        case .phone: "iphone"; case .community: "building.2.fill"; case .other: "square.grid.2x2"
        }
    }
}

private func paraEditar(_ m: Money) -> String { m.formatted().replacingOccurrences(of: "\u{00a0}€", with: "").replacingOccurrences(of: " €", with: "") }

/// Ingresar dinero en una cuenta común; opcionalmente queda anotada la salida en una cuenta propia (privada).
struct AportacionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<FinAccount> { $0.deletedAt == nil && $0.scopeRaw == "personal" && !$0.archived }, sort: \FinAccount.createdAt) private var personales: [FinAccount]
    let comunes: [FinAccount]
    @State private var importe = ""
    @State private var comun: FinAccount?
    @State private var desde: FinAccount?
    @State private var nota = ""
    @State private var fecha = Date.now
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text("Nueva aportación").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                JadeTextField("Importe (600,00)", text: $importe, keyboard: .decimalPad)
                if comunes.count > 1 {
                    Text("A qué cuenta común").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                    FlowLayout(spacing: JadeSpacing.xs) { ForEach(comunes) { c in Chip(LocalizedStringKey(c.name), activo: comun?.id == c.id) { comun = c } } }
                }
                Text("Anotar también la salida en").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                FlowLayout(spacing: JadeSpacing.xs) {
                    Chip("En ninguna", activo: desde == nil) { desde = nil }
                    ForEach(personales.filter { !$0.type.esDeuda }) { c in Chip(LocalizedStringKey(c.name), activo: desde?.id == c.id) { desde = c } }
                }
                Text("Esa salida es privada: solo la ves tú, y lo común no dice de dónde vino el dinero.").font(.jade(.footnote)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("Nota (opcional)", text: $nota, capitalization: .sentences)
                DatePicker("Fecha", selection: $fecha, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear { comun = comunes.first }
    }

    private func guardar() {
        guard let m = Money.parse(importe), m.cents > 0 else { aviso = "Escribe un importe mayor que cero."; return }
        guard let comun else { aviso = "Elige la cuenta común."; return }
        do {
            try model.repoComun()?.aportar(m, a: comun, desde: desde, notas: nota, fecha: fecha)
            model.actualizarPendientes(); model.pedirSync(); dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}

/// Alta de una hipoteca o préstamo común (crea su cuenta, lo que se debe) y edición de sus condiciones.
/// El nombre y lo pendiente de un préstamo ya creado se cambian en su cuenta.
struct PrestamoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var prestamo: FamLiability?
    @State private var nombre = ""
    @State private var entidad = ""
    @State private var principal = ""
    @State private var pendiente = ""
    @State private var cuota = ""
    @State private var interes = ""
    @State private var anos = ""
    @State private var inicio = Date.now
    @State private var aviso: LocalizedStringKey?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(prestamo == nil ? "Nuevo préstamo" : "Editar préstamo").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if prestamo == nil { JadeTextField("Nombre (Hipoteca, Coche…)", text: $nombre, capitalization: .sentences) }
                JadeTextField("Entidad (opcional)", text: $entidad, capitalization: .sentences)
                JadeTextField("Importe concedido (180.000)", text: $principal, keyboard: .decimalPad)
                if prestamo == nil { JadeTextField("Pendiente hoy (168.400)", text: $pendiente, keyboard: .decimalPad) }
                JadeTextField("Cuota mensual (720)", text: $cuota, keyboard: .decimalPad)
                JadeTextField("Interés anual en % (2,5)", text: $interes, keyboard: .decimalPad)
                JadeTextField("Plazo en años (30)", text: $anos, keyboard: .numberPad)
                DatePicker("Firmado el", selection: $inicio, in: ...Date.now, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep)
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .onAppear {
            guard let p = prestamo else { return }
            entidad = p.lender ?? ""; principal = paraEditar(Money(cents: p.principalCents)); cuota = paraEditar(p.monthlyPayment)
            interes = (Double(p.interestRateBp) / 100).formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "es_ES")))
            anos = String(p.termMonths / 12); inicio = DiaCalendario.fecha(p.startDate) ?? .now
        }
    }

    private func guardar() {
        guard prestamo != nil || !nombre.trimmingCharacters(in: .whitespaces).isEmpty else { aviso = "Ponle un nombre al préstamo."; return }
        guard let total = Money.parse(principal), total.cents > 0, let queda = prestamo == nil ? Money.parse(pendiente) : .zero, let mensual = Money.parse(cuota) else { aviso = "Revisa los importes. Escríbelos así: 1.234,50"; return }
        let tasa = Double(interes.replacingOccurrences(of: ",", with: ".")) ?? (interes.isEmpty ? 0 : -1)
        guard tasa >= 0, tasa <= 100 else { aviso = "Revisa el interés."; return }
        guard let plazo = Int(anos), plazo > 0, plazo <= 60 else { aviso = "Escribe el plazo en años."; return }
        do {
            if let p = prestamo {
                let banco = entidad.trimmingCharacters(in: .whitespaces)
                p.principalCents = total.cents; p.monthlyPaymentCents = mensual.cents; p.interestRateBp = Int((tasa * 100).rounded())
                // Un plazo que no es de años enteros se conserva si no se ha tocado.
                if plazo != p.termMonths / 12 { p.termMonths = plazo * 12 }
                p.startDate = DiaCalendario.texto(inicio); p.lender = banco.isEmpty ? nil : String(banco.prefix(80))
                try model.repoComun()?.guardar(p)
            } else {
                try model.repoComun()?.crearPrestamo(nombre: nombre, principal: total, pendiente: queda, interesBp: Int((tasa * 100).rounded()), meses: plazo * 12, inicio: inicio, cuota: mensual, entidad: entidad)
            }
            model.actualizarPendientes(); model.pedirSync(); dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }
}

/// Alta y edición de un suministro o de un seguro.
struct FijoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var seguro: FamInsurance?
    var suministro: FamUtility?
    @State private var esSeguro = false
    @State private var tipoSuministro: UtilityType = .electricity
    @State private var tipoSeguro: InsuranceType = .home
    @State private var compania = ""
    @State private var importe = ""
    @State private var ciclo: FixedCycle = .monthly
    @State private var conRenovacion = false
    @State private var renovacion = Date.now
    @State private var aviso: LocalizedStringKey?
    @State private var confirmandoBorrado = false

    private var nuevo: Bool { seguro == nil && suministro == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JadeSpacing.md) {
                Text(nuevo ? "Nuevo fijo" : "Editar fijo").font(.jade(.title1)).foregroundStyle(JadeColor.text)
                if nuevo {
                    HStack(spacing: JadeSpacing.xs) {
                        Chip("Suministro", activo: !esSeguro) { esSeguro = false; ciclo = .monthly }
                        Chip("Seguro", activo: esSeguro) { esSeguro = true; ciclo = .yearly }
                    }
                }
                FlowLayout(spacing: JadeSpacing.xs) {
                    if esSeguro { ForEach(InsuranceType.allCases, id: \.self) { t in Chip(LocalizedStringKey(t.titulo), activo: tipoSeguro == t) { tipoSeguro = t } } }
                    else { ForEach(UtilityType.allCases, id: \.self) { t in Chip(LocalizedStringKey(t.titulo), activo: tipoSuministro == t) { tipoSuministro = t } } }
                }
                JadeTextField("Compañía", text: $compania, capitalization: .words)
                Text(esSeguro ? "Prima por pago" : "Importe medio por recibo").font(.jade(.label)).foregroundStyle(JadeColor.textSecondary)
                JadeTextField("64,00", text: $importe, keyboard: .decimalPad)
                FlowLayout(spacing: JadeSpacing.xs) { ForEach(FixedCycle.allCases, id: \.self) { c in Chip(LocalizedStringKey(c.titulo), activo: ciclo == c) { ciclo = c } } }
                if esSeguro {
                    Toggle("Con fecha de renovación", isOn: $conRenovacion).font(.jade(.body)).tint(JadeColor.jadeDeep).foregroundStyle(JadeColor.text)
                    if conRenovacion { DatePicker("Renueva el", selection: $renovacion, displayedComponents: .date).environment(\.locale, Locale(identifier: "es_ES")).tint(JadeColor.jadeDeep) }
                }
                if let aviso { Text(aviso).font(.jade(.callout)).foregroundStyle(JadeColor.danger) }
                JadeButton("Guardar") { guardar() }
                if !nuevo { JadeButton("Borrar", variant: .secondary) { confirmandoBorrado = true } }
                JadeButton("Cancelar", variant: .secondary) { dismiss() }
            }
            .padding(JadeSpacing.screenMargin)
        }
        .background(JadeColor.bg)
        .presentationDetents([.large])
        .confirmationDialog("¿Borrar este fijo?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { borrar() }
            Button("Cancelar", role: .cancel) {}
        }
        .onAppear(perform: cargar)
    }

    private func cargar() {
        if let s = seguro {
            esSeguro = true; tipoSeguro = s.type; compania = s.provider; importe = paraEditar(s.premium); ciclo = s.cycle
            if let f = DiaCalendario.fecha(s.renewalDate) { conRenovacion = true; renovacion = f }
        } else if let u = suministro {
            tipoSuministro = u.type; compania = u.provider; importe = paraEditar(u.average); ciclo = u.cycle
        }
    }

    private func guardar() {
        let n = compania.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { aviso = "Escribe la compañía."; return }
        guard let m = Money.parse(importe), m.cents >= 0 else { aviso = "No entiendo ese importe. Escríbelo así: 1.234,50"; return }
        guard let repo = model.repoComun() else { return }
        do {
            if let s = seguro {
                s.type = tipoSeguro; s.provider = n; s.premiumCents = m.cents; s.cycle = ciclo; s.renewalDate = conRenovacion ? DiaCalendario.texto(renovacion) : nil
                try repo.guardar(s)
            } else if let u = suministro {
                u.type = tipoSuministro; u.provider = n; u.avgAmountCents = m.cents; u.cycle = ciclo
                try repo.guardar(u)
            } else if esSeguro {
                try repo.crearSeguro(tipoSeguro, compania: n, prima: m, ciclo: ciclo, renovacion: conRenovacion ? renovacion : nil)
            } else {
                try repo.crearSuministro(tipoSuministro, compania: n, media: m, ciclo: ciclo)
            }
            model.actualizarPendientes(); model.pedirSync(); dismiss()
        } catch { aviso = "No se ha podido guardar." }
    }

    private func borrar() {
        if let s = seguro { try? model.repoComun()?.eliminar(s) }
        if let u = suministro { try? model.repoComun()?.eliminar(u) }
        model.actualizarPendientes(); model.pedirSync(); dismiss()
    }
}
