import AVFoundation
import SwiftUI
import UIKit
import VisionKit

/// Finds the record behind a slip's barcode. Nothing is saved by scanning: leaving through the gate is its own button.
struct ScanBody: View {
    let target: String
    let live: Bool
    let fill: (([String: J]) -> Bool)?
    let done: () -> Void
    @State private var typed = ""
    @State private var found: J?
    @State private var problem: String?
    @State private var busy = false
    @State private var light = false
    @State private var asking = false
    @State private var model = Model.shared
    @Environment(\.scenePhase) private var phase

    private var camera: Bool { DataScannerViewController.isSupported }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if camera, found == nil, problem == nil {
                    ZStack(alignment: .bottomTrailing) {
                        Camera(on: live && !busy && phase == .active, light: light) { code in UIImpactFeedbackGenerator(style: .medium).impactOccurred(); look(code) }
                        Button { light.toggle() } label: { Image(systemName: light ? "flashlight.on.fill" : "flashlight.off.fill").frame(width: 30, height: 30) }.buttonStyle(.glass).buttonBorderShape(.circle).padding(12).accessibilityLabel(say("Light", "আলো"))
                    }.frame(height: 360).clipShape(.rect(cornerRadius: 26, style: .continuous))
                    Text(say("Hold the barcode or QR code of a slip in the picture.", "স্লিপের বারকোড বা কিউআর কোড ছবির মধ্যে ধরুন।")).font(face(.subheadline)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if let found { answer(found) } else if let problem {
                    VStack(spacing: 12) {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").font(face(.body, .semibold)).foregroundStyle(Color.bad)
                        Button(say("Scan again", "আবার স্ক্যান করুন")) { self.problem = nil }.buttonStyle(Pill(main: true, big: true))
                    }.padding(18).frame(maxWidth: .infinity).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                }
                if found == nil {
                    HStack(spacing: 8) {
                        TextField(say("Or type the number", "অথবা নম্বর লিখুন"), text: $typed).font(face(.body)).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.search).onSubmit { look(typed) }
                        Button { look(typed) } label: { if busy { ProgressView() } else { Image(systemName: "arrow.right") } }.buttonStyle(Pill(main: true)).disabled(typed.isEmpty || busy).accessibilityLabel(say("Find", "খুঁজুন"))
                    }.padding(.leading, 16).padding(6).background(Color.card, in: .capsule)
                }
            }.padding(16).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }.background(Color.ground).scrollDismissesKeyboard(.interactively)
    }

    private func look(_ code: String) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).ascii
        guard !code.isEmpty, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let j = try await Site.shared.json("/scan?code=\(Site.escape(code))&target=\(Site.escape(target))", headers: ["X-Coldstorage-Live": "1", "X-Live-Scope": model.scope])
                if let fill, !j["fields"].map.isEmpty, fill(j["fields"].map) { UINotificationFeedbackGenerator().notificationOccurred(.success); return done() }
                withAnimation(.snappy(duration: 0.3)) { found = j }
            } catch { withAnimation(.snappy(duration: 0.3)) { problem = Model.words(error) } }
        }
    }

    private func answer(_ j: J) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(Color.good)
                Text(j["reference"].s).font(.title2.weight(.bold)).textSelection(.enabled)
                Spacer(minLength: 0)
                if let s = j["status"].text { Badge(text: s) }
            }
            VStack(spacing: 0) { ForEach(j["details"].list.indices, id: \.self) { i in Fact(f: J(["l": j["details"][i]["label"].s, "v": j["details"][i]["value"].s])) } }
            if let m = j["message"].text { Text(m).font(face(.subheadline)).foregroundStyle(.secondary) }
            if j["exit"].has {
                Button { asking = true } label: { Text(j["exit"]["label"].s).frame(maxWidth: .infinity) }.buttonStyle(Pill(main: true, big: true)).disabled(busy)
                    .alert(j["exit"]["label"].s + "?", isPresented: $asking) {
                        Button(j["exit"]["label"].s) { leave(j["exit"]) }
                        Button(say("Cancel", "বাতিল"), role: .cancel) {}
                    } message: { Text(j["reference"].s) }
            }
            ForEach(j["links"].list.indices, id: \.self) { i in
                Button { done(); model.open(Self.path(j["links"][i]["url"].s)) } label: { Text(j["links"][i]["label"].s).frame(maxWidth: .infinity) }.buttonStyle(Pill(main: !j["exit"].has && i == 0, big: true))
            }
            Button { withAnimation(.snappy(duration: 0.3)) { found = nil; typed = "" } } label: { Text(say("Scan again", "আবার স্ক্যান করুন")).frame(maxWidth: .infinity) }.buttonStyle(Pill(big: true))
        }.padding(18).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
    }

    private func leave(_ exit: J) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let page = try await model.send(Self.path(exit["action"].s), exit["fields"].map.map { ($0.key, $0.value.s) })
                if !page.flash.contains(where: { $0["tone"].s == "error" }) { found = nil; typed = ""; model.changed(); done() }
            } catch { model.toast = .init(text: Model.words(error), bad: true) }
        }
    }

    /// The website answers with whole addresses; only its own are followed.
    private static func path(_ address: String) -> String {
        if address.hasPrefix("/") { return address }
        guard let u = URLComponents(string: address), u.host == URL(string: Site.address)?.host() || u.host == Site.host else { return "/" }
        return (u.percentEncodedPath.isEmpty ? "/" : u.percentEncodedPath) + (u.percentEncodedQuery.map { "?" + $0 } ?? "") + (u.percentEncodedFragment.map { "#" + $0 } ?? "")
    }
}

struct ScanScreen: View {
    let live: Bool
    var body: some View {
        ScanBody(target: "/", live: live, fill: nil) {}.navigationTitle(say("Scan a slip", "স্লিপ স্ক্যান করুন")).navigationBarTitleDisplayMode(.large).environment(Desk("/")).toolbar { Bars() }
    }
}

struct ScanSheet: View {
    let target: String
    let fill: (([String: J]) -> Bool)?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScanBody(target: target, live: true, fill: fill) { dismiss() }.environment(Desk("/")).navigationTitle(say("Scan a slip", "স্লিপ স্ক্যান করুন")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
        }.presentationDragIndicator(.visible)
    }
}

/// Apple's own barcode camera.
private struct Camera: UIViewControllerRepresentable {
    let on: Bool, light: Bool
    let read: (String) -> Void

    func makeCoordinator() -> Ear { Ear() }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.code39, .code128, .qr])], qualityLevel: .balanced, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: DataScannerViewController, context: Context) {
        context.coordinator.read = read
        if on, !c.isScanning { try? c.startScanning() } else if !on, c.isScanning { c.stopScanning() }
        guard on, let lamp = AVCaptureDevice.default(for: .video), lamp.hasTorch, (lamp.torchMode == .on) != light, (try? lamp.lockForConfiguration()) != nil else { return }
        lamp.torchMode = light ? .on : .off
        lamp.unlockForConfiguration()
    }
    static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Ear) { c.stopScanning() }

    final class Ear: NSObject, DataScannerViewControllerDelegate {
        var read: (String) -> Void = { _ in }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items { if let text = b.payloadStringValue { return read(text) } }
        }
    }
}

/// What lies in one pocket of the store.
struct PocketSheet: View {
    let id: String
    @State private var j: J?
    @State private var problem: String?
    @State private var model = Model.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let j {
                    let at = j["location"], lots = j["lots"].list
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(spacing: 0) {
                            fact(say("Free", "খালি"), at["free_sacks"]); fact(say("Sacks inside", "রাখা বস্তা"), at["stock_sacks"])
                            fact(say("Capacity", "ধারণক্ষমতা"), at["capacity_sacks"]); fact(say("Reserved", "সংরক্ষিত"), at["reserved_sacks"])
                        }.padding(.horizontal, 16).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                        if lots.isEmpty { Text(say("This pocket is empty.", "এই পকেট খালি।")).font(face(.body)).foregroundStyle(.secondary).padding(.horizontal, 4) }
                        ForEach(lots.indices, id: \.self) { i in
                            Button { dismiss(); model.open("/lots?record_id=\(lots[i]["lot_id"].s)&lot_id=\(lots[i]["lot_id"].s)") } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(lots[i]["lot_number"].s).font(.body.weight(.bold))
                                        Text(lots[i]["customer"].s).font(face(.subheadline)).foregroundStyle(.secondary)
                                        if lots[i]["rotation_due"].on { Badge(text: say("Turning is due", "পাল্টানোর সময় হয়েছে"), tone: "warn") }
                                    }
                                    Spacer()
                                    Text(say("\(number(lots[i]["sacks"])) sacks", "\(number(lots[i]["sacks"])) বস্তা")).font(face(.body, .bold))
                                }.padding(16).background(Color.card, in: .rect(cornerRadius: 22, style: .continuous))
                            }.buttonStyle(Press())
                        }
                        if at["kind"].s == "pocket", !lots.isEmpty, model.can("/transfers") {
                            HStack {
                                Button(say("Move sacks", "বস্তা স্থানান্তর")) { dismiss(); model.open("/transfers?pocket=\(id)") }.buttonStyle(Pill(big: true))
                                Button(say("Turn sacks", "বস্তা পাল্টান")) { dismiss(); model.open("/rotations?location_id=\(id)") }.buttonStyle(Pill(main: true, big: true))
                            }
                        }
                    }.padding(16)
                } else if let problem { Text(problem).font(face(.body)).foregroundStyle(Color.bad).padding(24) } else { ProgressView().padding(60) }
            }
            .background(Color.ground).navigationTitle(j?["location"]["code"].s ?? "").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .task { do { j = try await Site.shared.json("/stock-flows/pocket?location_id=\(Site.escape(id))") } catch { problem = Model.words(error) } }
        }
    }
    private func number(_ v: J) -> String { v.has ? v.i.formatted(.number.locale(Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en_IN"))) : "—" }
    private func fact(_ l: String, _ v: J) -> some View { Fact(f: J(["l": l, "v": number(v)])) }
}
