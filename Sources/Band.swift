import CoreBluetooth
import SwiftUI

/// Opaska Whoop obok jej własnej aplikacji: korzysta z parowania, które ta aplikacja już zrobiła, i sama niczego nie paruje.
final class Band: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var state = "wyłączona"
    @Published private(set) var ready = false
    @Published private(set) var taps = 0
    @Published var on = UserDefaults.standard.bool(forKey: "opaska") { didSet { UserDefaults.standard.set(on, forKey: "opaska"); on ? open() : close() } }
    var tapped: () -> Void = {}
    var note: (String) -> Void = { _ in }

    private static func id(_ n: Int) -> CBUUID { CBUUID(string: "fd4b000\(n)-cce1-4033-93ce-002d5875f58a") }
    private var central: CBCentralManager?, strap: CBPeripheral?, write: CBCharacteristic?
    private var seq: UInt8 = 0, last: UInt32 = 0, greeted = false, retry: Timer?

    func open() {
        guard on else { return }
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) } else { find() }
        retry?.invalidate()
        retry = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in if self?.strap == nil { self?.find() } }
    }

    private func close() {
        retry?.invalidate()
        if let strap { central?.cancelPeripheralConnection(strap) }
        reset()
        central = nil
        set("wyłączona")
    }
    private func reset() { strap = nil; write = nil; ready = false; greeted = false }
    private func set(_ s: String) { if s != state { state = s; note("OPASKA: " + s) } }

    /// Opaska połączona z aplikacją Whoop nie ogłasza się, więc biorę ją z listy połączonych, a nie z wyszukiwania.
    private func find() {
        guard let central, central.state == .poweredOn, strap == nil else { return }
        var p = central.retrieveConnectedPeripherals(withServices: [Self.id(1)]).first
        if p == nil { p = central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180D"), CBUUID(string: "180F"), CBUUID(string: "180A")]).first { ($0.name ?? "").lowercased().contains("whoop") } }
        if p == nil, let s = UserDefaults.standard.string(forKey: "opaskaId"), let u = UUID(uuidString: s) { p = central.retrievePeripherals(withIdentifiers: [u]).first }
        guard let p else { set("nie widzę opaski, otwórz aplikację Whoop"); return }
        strap = p
        p.delegate = self
        set("łączę")
        central.connect(p)
    }

    func buzz(_ b: BandWire.Buzz) {
        guard ready, let strap, let write else { return }
        seq &+= 1
        strap.writeValue(BandWire.buzz(b, seq), for: write, type: .withResponse)
    }

    // MARK: Bluetooth

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: find()
        case .unauthorized: set("brak zgody na Bluetooth")
        case .poweredOff: reset(); set("Bluetooth wyłączony")
        default: break
        }
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        UserDefaults.standard.set(p.identifier.uuidString, forKey: "opaskaId")
        p.discoverServices([Self.id(1)])
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { reset(); set("nie połączyło: " + (error?.localizedDescription ?? "?")) }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard on else { return }
        reset()
        set("rozłączona")
        find()
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.id(1) }) else { set("to nie jest Whoop 5.0 ani MG"); return }
        p.discoverCharacteristics([Self.id(2), Self.id(3), Self.id(4)], for: s)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] {
            if c.uuid == Self.id(2) { write = c } else { p.setNotifyValue(true, for: c) }
        }
        if write == nil { set("opaska nie przyjmuje poleceń") }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { set("odmowa: " + error.localizedDescription); return }
        guard c.uuid == Self.id(4), let write, !greeted else { return }
        greeted = true
        seq = 1
        p.writeValue(BandWire.hello(seq), for: write, type: .withResponse)
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error { ready = false; set("odmowa: " + error.localizedDescription); return }
        if !ready { ready = true; set("połączona") }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.id(4), let d = c.value, let t = BandWire.tap(d), t != last else { return }
        last = t
        // Przy zgrywaniu historii opaska powtarza stare zdarzenia.
        guard abs(Date().timeIntervalSince1970 - Double(t)) < 15 else { note("OPASKA: stare stuknięcie, pomijam"); return }
        taps += 1
        note("OPASKA: podwójne stuknięcie")
        tapped()
    }
}

struct BandSection: View {
    @ObservedObject var band: Band
    @EnvironmentObject var l: Listener
    var body: some View {
        Section {
            Toggle("Połącz z opaską", isOn: $band.on)
            if band.on {
                LabeledContent("Opaska", value: band.state)
                LabeledContent("Stuknięcia", value: "\(band.taps)")
                Toggle("Trening: stuknięcie zapisuje serię", isOn: Binding(get: { l.training }, set: { l.train($0) }))
                HStack {
                    Button("Krótko") { band.buzz(.tap) }; Spacer()
                    Button("Dwa razy") { band.buzz(.double) }; Spacer()
                    Button("Długo") { band.buzz(.long) }
                }.buttonStyle(.borderless).disabled(!band.ready)
            }
        } header: { Text("Whoop") } footer: {
            Text("Działa obok aplikacji Whoop, tylko z 5.0 i MG. Powiedz „Pager, zaczynam trening”: dwa stuknięcia zapisują serię z sugestii, a kolejne dwa w ciągu 10 sekund ją cofają. Poza treningiem dwa stuknięcia zastępują słowo „Pager”, gdy słucha.")
        }
    }
}
