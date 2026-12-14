// Salud directa de Apple Salud con HealthKit (RASD R47): sustituye al atajo «Salud → vault».
// Manda a _sistema/salud_ios/ el mismo texto que el atajo, así que salud.py importar no cambia.
// Permiso del 28/11 y del 11/12 (Personal/Sobre-mi.md): sueño, pasos, ejercicio, FC, VFC y entrenos.
import Foundation
import HealthKit
import Security

@MainActor
final class Salud {
    static let shared = Salud()
    private let store = HKHealthStore()
    private let sueno = HKCategoryType(.sleepAnalysis)
    private var tipos: Set<HKObjectType> {
        [sueno, HKQuantityType(.stepCount), HKQuantityType(.appleExerciseTime), HKQuantityType(.restingHeartRate),
         HKQuantityType(.heartRate), HKQuantityType(.heartRateVariabilitySDNN), HKObjectType.workoutType()]
    }
    private let ultimoEnvio = "salud.ultimoEnvio"

    /// Pide permiso (iOS solo lo enseña la primera vez) y activa el aviso de sueño nuevo en segundo plano.
    func preparar() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try? await store.requestAuthorization(toShare: [], read: tipos)
        _ = try? await store.enableBackgroundDelivery(for: sueno, frequency: .immediate)
        let q = HKObserverQuery(sampleType: sueno, predicate: nil) { _, fin, _ in
            nonisolated(unsafe) let fin = fin  // HealthKit permite llamarlo desde cualquier hilo
            Task { @MainActor in await Salud.shared.enviar(forzar: false); fin() }
        }
        store.execute(q)
    }

    /// Como mucho un envío cada 6 h, salvo que se fuerce.
    func enviar(forzar: Bool) async {
        let ahora = Date()
        if !forzar, let u = UserDefaults.standard.object(forKey: ultimoEnvio) as? Date, ahora.timeIntervalSince(u) < 6 * 3600 { return }
        guard let con = Conexion.leer() else { return }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        iso.timeZone = .current
        var t = "enviado: \(iso.string(from: ahora))\n"
        let dia = ahora.addingTimeInterval(-24 * 3600)
        if let v = await total(.stepCount, .count(), desde: dia) { t += "pasos_24h: \(Int(v))\n" }
        if let v = await total(.appleExerciseTime, .minute(), desde: dia) { t += "ejercicio_24h: \(Int(v))\n" }
        let lpm = HKUnit.count().unitDivided(by: .minute())
        if let v = await media(.restingHeartRate, lpm, desde: dia) { t += "fc_reposo: \(Int(v.rounded()))\n" }
        if let v = await media(.heartRate, lpm, desde: dia) { t += "fc_media: \(Int(v.rounded()))\n" }
        if let v = await media(.heartRateVariabilitySDNN, .secondUnit(with: .milli), desde: dia) { t += "vfc: \(Int(v.rounded()))\n" }
        let e = await entrenos(desde: dia)
        if !e.isEmpty { t += "entrenos: \(e.joined(separator: "; "))\n" }
        t += "sueno:\n"
        for s in await muestrasSueno(desde: ahora.addingTimeInterval(-48 * 3600)) {
            t += "\(iso.string(from: s.startDate))|\(iso.string(from: s.endDate))|\(nombre(s.value))\n"
        }
        // Sin ningún dato (permiso aún sin aceptar o Salud vacía) no se sube nada ni se cuenta como enviado,
        // para que el siguiente intento no espere 6 h (12:36 del 14/12: se envió vacío y bloqueó el reintento).
        guard t.split(separator: "\n").count > 2 else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HH-mm"
        if await subir(con, ruta: "_sistema/salud_ios/\(f.string(from: ahora))-app.txt", texto: t) {
            UserDefaults.standard.set(ahora, forKey: ultimoEnvio)
        }
    }

    private func nombre(_ v: Int) -> String {  // lo que entiende salud.py (NO_DORMIDO: cama, awake…)
        switch HKCategoryValueSleepAnalysis(rawValue: v) {
        case .inBed: return "inBed"
        case .awake: return "awake"
        case .asleepCore: return "asleepCore"
        case .asleepDeep: return "asleepDeep"
        case .asleepREM: return "asleepREM"
        default: return "asleep"
        }
    }

    private func total(_ id: HKQuantityTypeIdentifier, _ u: HKUnit, desde: Date) async -> Double? {
        await estadistica(id, .cumulativeSum, desde: desde) { $0.sumQuantity()?.doubleValue(for: u) }
    }

    private func media(_ id: HKQuantityTypeIdentifier, _ u: HKUnit, desde: Date) async -> Double? {
        await estadistica(id, .discreteAverage, desde: desde) { $0.averageQuantity()?.doubleValue(for: u) }
    }

    private func estadistica(_ id: HKQuantityTypeIdentifier, _ op: HKStatisticsOptions, desde: Date,
                             _ valor: @escaping @Sendable (HKStatistics) -> Double?) async -> Double? {
        await withCheckedContinuation { c in
            let p = HKQuery.predicateForSamples(withStart: desde, end: Date())
            store.execute(HKStatisticsQuery(quantityType: HKQuantityType(id), quantitySamplePredicate: p, options: op) { _, r, _ in
                c.resume(returning: r.flatMap(valor))
            })
        }
    }

    private func muestrasSueno(desde: Date) async -> [HKCategorySample] {
        await withCheckedContinuation { c in
            let p = HKQuery.predicateForSamples(withStart: desde, end: Date())
            let orden = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            store.execute(HKSampleQuery(sampleType: sueno, predicate: p, limit: HKObjectQueryNoLimit, sortDescriptors: orden) { _, r, _ in
                c.resume(returning: (r as? [HKCategorySample]) ?? [])
            })
        }
    }

    private func entrenos(desde: Date) async -> [String] {  // «Correr 30» (tipo y minutos)
        await withCheckedContinuation { c in
            let p = HKQuery.predicateForSamples(withStart: desde, end: Date())
            store.execute(HKSampleQuery(sampleType: .workoutType(), predicate: p, limit: 20, sortDescriptors: nil) { _, r, _ in
                c.resume(returning: ((r as? [HKWorkout]) ?? []).map { "\($0.workoutActivityType.nombre) \(Int($0.duration / 60))" })
            })
        }
    }

    private func subir(_ con: Conexion, ruta: String, texto: String) async -> Bool {
        guard let url = URL(string: "https://api.github.com/repos/\(con.own)/\(con.rep)/contents/\(ruta)") else { return false }
        var r = URLRequest(url: url)
        r.httpMethod = "PUT"
        r.setValue("Bearer \(con.tok)", forHTTPHeaderField: "Authorization")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["message": "salud (app)", "content": Data(texto.utf8).base64EncodedString()])
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return false }
        return (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
    }
}

extension HKWorkoutActivityType {
    var nombre: String {
        switch self {
        case .running: "Correr"
        case .walking: "Caminar"
        case .cycling: "Bici"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Gimnasio"
        case .swimming: "Nadar"
        case .soccer: "Fútbol"
        case .hiking: "Senderismo"
        default: "Entreno"
        }
    }
}

/// Conexión con GitHub: la misma que guarda el panel en Ajustes (own, rep, tok), copiada al llavero del iPhone
/// para poder enviar en segundo plano sin abrir el panel. Nunca se escribe en ningún archivo.
struct Conexion: Codable {
    let own: String, rep: String, tok: String
    private static let cuenta = "github-panel"

    static func leer() -> Conexion? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: cuenta,
                                kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Conexion.self, from: d)
    }

    static func guardar(_ c: Conexion) {
        guard !c.own.isEmpty, !c.tok.isEmpty, let d = try? JSONEncoder().encode(c) else { return }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: cuenta]
        SecItemDelete(q as CFDictionary)
        var nuevo = q
        nuevo[kSecValueData as String] = d
        nuevo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(nuevo as CFDictionary, nil)
    }
}
