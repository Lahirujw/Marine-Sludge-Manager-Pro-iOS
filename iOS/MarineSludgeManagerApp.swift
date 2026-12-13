import SwiftUI
import UIKit
import MarineCore

@main
struct MarineSludgeManagerApp: App {
    var body: some Scene { WindowGroup { CalculatorView() } }
}

struct CalculatorView: View {
    @State private var tank = TankEngine.transferNames[0]
    @State private var reverse = false
    @State private var input = ""
    private let engine = Result { try TankEngine() }
    private let navy = Color(red: 0.05, green: 0.14, blue: 0.23)
    private let teal = Color(red: 0.0, green: 0.71, blue: 0.70)
    private func fmt(_ n: Double, _ digits: Int = 3) -> String { String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), digits, n) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("ENGINEERING CALCULATOR").font(.caption.weight(.semibold)).foregroundStyle(teal)
                    Text("Marine Sludge\nManager Pro").font(.largeTitle.bold()).foregroundStyle(.white)
                    Text("iOS development preview • Offline").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Tank calibration").font(.headline)
                        Picker("Tank", selection: $tank) { ForEach(TankEngine.names, id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu)
                        Picker("Calculation", selection: $reverse) { Text("Sounding → Volume").tag(false); Text("Volume → Sounding").tag(true) }.pickerStyle(.segmented)
                        Text(reverse ? "Volume (m³)" : "Sounding (cm)").font(.subheadline)
                        TextField(reverse ? "Enter volume" : "Enter sounding", text: $input).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                        if case .success(let e) = engine {
                            if let capacity = try? e.maxM3(tank), let maxCm = try? e.maxCm(tank), let min = try? e.initialM3(tank) {
                                Text("Calibration: 0–\(fmt(maxCm,2)) cm • \(fmt(min))–\(fmt(capacity)) m³").font(.caption).foregroundStyle(.secondary)
                            }
                            resultView(e)
                        } else { Text("Calibration could not be loaded. Calculation unavailable.").foregroundStyle(.red) }
                    }.padding(18).background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                    VStack(alignment:.leading,spacing:8){
                        Label("Development preview", systemImage: "hammer").font(.headline)
                        Text("V0.2.0: Tank calculator. Transfer replay and M02 reconciliation engines are implemented and tested, but their entry screens, persistent Daily Register, inventory charts, history and backup import/export are not yet implemented. Do not use this preview as an operational record or substitute for authorised vessel tables.").font(.footnote)
                    }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:16))
                }.padding(20)
            }.background(navy).navigationBarHidden(true)
            .onChange(of: tank) { _,_ in input = "" }
            .onChange(of: reverse) { _,_ in input = "" }
            .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to:nil, from:nil, for:nil) } } }
        }
    }
    @ViewBuilder private func resultView(_ e: TankEngine) -> some View {
        let value = Double(input.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:"."))
        if input.isEmpty { Text("Enter a value to calculate.").foregroundStyle(.secondary) }
        else if let value {
            if let converted = try? (reverse ? e.sounding(tank,value) : e.volume(tank,value)) {
                let volume = reverse ? value : converted
                VStack(alignment:.leading,spacing:8) {
                    Text(reverse ? "Calculated sounding" : "Calculated volume").font(.caption)
                    Text(reverse ? "\(fmt(converted,2)) cm" : "\(fmt(converted)) m³").font(.system(size:36,weight:.bold,design:.rounded)).foregroundStyle(teal)
                    Text(reverse ? "Entered volume: \(input) m³" : "Entered sounding: \(input) cm").font(.subheadline)
                    if let fraction = try? e.fullness(tank,volume) {
                        ProgressView(value: min(1,max(0,fraction/100))).tint(teal)
                        Text("\(fmt(fraction,1))% of calibrated capacity").font(.caption)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            } else { Text("Value outside the selected tank’s calibration range.").foregroundStyle(.red) }
        } else { Text("Enter a valid numeric value.").foregroundStyle(.red) }
    }
}
