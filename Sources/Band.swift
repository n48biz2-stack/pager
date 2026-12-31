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
        if ready { for k in mine.keys where k != 1 { send { BandPlan.clear(k, $0) } } }   // nic po sobie nie zostawiam
        mine = [:]
        stored = []
        if let strap, let central { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { central.cancelPeripheralConnection(strap) } }
        reset()
        central = nil
        set("wyłączona")
    }
    private func reset() { strap = nil; write = nil; ready = false; greeted = false; phase = 0; asked = [:]; writes = [] }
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

    func buzz(times n: Int) { if ready { send { BandPlan.now(n, $0) } } }

    // MARK: Przypomnienia w opasce

    @Published private(set) var stored: [Date] = []      // co opaska naprawdę potwierdziła
    @Published private(set) var storing = ""
    var fired: () -> Void = {}
    private var planned = false   // dopóki przypomnienia się nie wczytają, opaski nie ruszam, bo pusty plan by ją wyczyścił
    private var skipped = 0
    private var want: [BandPlan.Want] = [], read: [Int: UInt32] = [:], asked: [UInt8: Int] = [:], writes: Set<UInt8> = []
    private var phase = 0, busySince = Date.distantPast, again = false, alarmAt = Date.distantPast
    private var mine: [Int: UInt32] {
        get { (UserDefaults.standard.dictionary(forKey: "opaskaAlarmy") as? [String: Int] ?? [:]).reduce(into: [:]) { if let k = Int($1.key) { $0[k] = UInt32($1.value) } } }
        set { UserDefaults.standard.set(newValue.reduce(into: [String: Int]()) { $0["\($1.key)"] = Int($1.value) }, forKey: "opaskaAlarmy") }
    }
    private var now: UInt32 { UInt32(Date().timeIntervalSince1970) }
    var justRang: Bool { Date().timeIntervalSince(alarmAt) < 90 }
    func holds(_ d: Date) -> Bool { mine.values.contains(UInt32(d.timeIntervalSince1970)) }

    func plan(_ w: [BandPlan.Want]) { want = w; planned = true; sync() }

    /// Najpierw odczyt wszystkich alarmów, potem tylko potrzebne zmiany, na końcu odczyt na potwierdzenie.
    private func sync() {
        guard on, ready, planned else { return }
        guard phase == 0 || Date().timeIntervalSince(busySince) > 30 else { again = true; return }
        again = false
        ask(1)
    }
    private func ask(_ p: Int) {
        phase = p
        busySince = Date()
        read = [:]
        asked = [:]
        for k in BandPlan.slots { asked[send { BandPlan.read(k, $0) }] = k }
    }
    @discardableResult private func send(_ make: (UInt8) -> Data) -> UInt8 {
        seq &+= 1
        if let strap, let write { strap.writeValue(make(seq), for: write, type: .withResponse) }
        return seq
    }
    private func answered(_ d: Data) {
        guard let r = BandPlan.reply(d), r.result != 2 else { return }
        if r.command == 67, let k = asked.removeValue(forKey: r.seq) {
            if r.result == 1, let t = BandPlan.time(r.body), t.slot == k { read[k] = t.at }
            if asked.isEmpty { phase == 1 ? change() : confirm() }
        } else if writes.remove(r.seq) != nil {
            if r.result != 1 { note("OPASKA: alarm odrzucony, kod \(r.result), \(r.body.prefix(2).map(String.init).joined(separator: " "))") }
            if writes.isEmpty, phase == 2 { ask(3) }
        }
    }
    private func change() {
        guard !read.isEmpty else { phase = 0; storing = "opaska nie oddaje alarmów"; note("OPASKA: " + storing); return }
        if read.count < 6 { note("OPASKA: odczytane alarmy \(read.keys.sorted())") }
        let s = BandPlan.steps(read: read, mine: mine, want: want, now: now)
        skipped = s.skipped
        guard !s.set.isEmpty || !s.clear.isEmpty else { mine = s.mine; confirm(); return }
        // Zapamiętane przed wysłaniem, żeby po zerwaniu połączenia nie wziąć własnego alarmu za cudzy.
        mine = mine.merging(s.mine) { $1 }
        phase = 2
        writes = []
        for k in s.clear { writes.insert(send { BandPlan.clear(k, $0) }) }
        for (k, w) in s.set { writes.insert(send { BandPlan.set(k, w, $0) }) }
    }
    private func confirm() {
        phase = 0
        let have = mine.filter { read[$0.key] == $0.value && $0.value > now }
        mine = have
        stored = have.values.sorted().map { Date(timeIntervalSince1970: Double($0)) }
        let s = want.isEmpty ? "brak przypomnień" : "zapisane: \(have.count)" + (skipped > 0 ? ", tuż przy budziku: \(skipped), tylko w telefonie" : "")
        if s != storing { storing = s; note("OPASKA: " + s) }
        if again { sync() }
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
        if let error { if !ready { set("odmowa: " + error.localizedDescription) } else { note("OPASKA: polecenie nie przeszło, " + error.localizedDescription) }; return }
        if !ready { ready = true; set("połączona"); sync() }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let d = c.value else { return }
        if c.uuid == Self.id(3) { answered(d); return }
        guard c.uuid == Self.id(4), let e = BandWire.event(d) else { return }
        // Alarm zagrał albo ktoś go skasował. Zdarzenie budzi Pagera, więc od razu dopisuje następne.
        if e.id == 57 { alarmAt = Date(); note("OPASKA: wibruje alarm"); fired(); return }
        if e.id == 59, phase == 0, Date().timeIntervalSince(busySince) > 60, Date().timeIntervalSince(alarmAt) > 60 { sync(); return }
        guard e.id == 14, e.at != last else { return }
        let t = e.at
        last = t
        // Przy zgrywaniu historii opaska powtarza stare zdarzenia.
        guard abs(Date().timeIntervalSince1970 - Double(t)) < 15 else { note("OPASKA: stare stuknięcie, pomijam"); return }
        // To stuknięcie tylko uciszyło alarm.
        guard Date().timeIntervalSince(alarmAt) > 60 else { return }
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
                ForEach(l.board.items) { i in
                    Toggle("\(i.name), \(i.hour):00", isOn: Binding(get: { l.onWrist(i) }, set: { l.setOnWrist(i, $0) }))
                }
                LabeledContent("W opasce", value: band.storing.isEmpty ? "–" : band.storing)
                ForEach(band.stored, id: \.self) { Text($0, format: .dateTime.weekday().day().month().hour().minute()).foregroundStyle(.secondary) }
                HStack {
                    Button("Krótko") { band.buzz(.tap) }; Spacer()
                    Button("Dwa razy") { band.buzz(.double) }; Spacer()
                    Button("Długo") { band.buzz(.long) }
                }.buttonStyle(.borderless).disabled(!band.ready)
            }
        } header: { Text("Whoop") } footer: {
            Text("Przypomnienia i terminy Pager zapisuje w opasce, więc wibruje sama, także gdy telefon śpi: dwa impulsy to przypomnienie, trzy to termin. Rzeczy z Tablicy wibrują codziennie, jeśli nie są jeszcze zrobione. Budzika Whoop Pager nie rusza. Powiedz: Pager, zawibruj dwa razy o 17, żeby przypomnieć o praniu.")
        }
    }
}
