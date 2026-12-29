import AVKit
import PhotosUI
import StoreKit
import simd
import SwiftUI

/// Copie éphémère fournie par le sélecteur iOS. La vidéo d'origine reste dans Photos.
final class AnalystClip: Transferable, Sendable {
    let url: URL
    init(_ original: URL) throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("bcr-analyst-\(UUID())").appendingPathExtension(original.pathExtension)
        try FileManager.default.copyItem(at: original, to: file)
        url = file
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try AnalystClip($0.file) }
    }
}

extension View {
    func analystCard() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.lg)
            .background(Brand.raised, in: RoundedRectangle(cornerRadius: Brand.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Brand.radius, style: .continuous).strokeBorder(Brand.hairline))
    }
    func analystNote() -> some View {
        self.font(Brand.TypeStyle.caption).foregroundStyle(Brand.soft).fixedSize(horizontal: false, vertical: true)
    }
}

extension Double {
    var clockLabel: String { String(format: "%02d:%02d", Int(self)/60, Int(self)%60) }
}

struct AnalystView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var account = AccountStore.shared
    @StateObject private var wallet = AnalystWallet()
    @State private var selection: PhotosPickerItem?
    @State private var clip: AnalystClip?
    @State private var frame: UIImage?
    @State private var duration = 0.0
    @State private var setup = AnalystSetup()
    @State private var confirmed = false
    @State private var progress = 0.0
    @State private var operation: Task<Void,Never>?
    @State private var scanning = false
    @State private var report: AnalystReport?
    @State private var trajectory: [ShuttleDot] = []
    @State private var demo = false
    @State private var showReport = false
    @State private var deleteReport: AnalystReport?
    @State private var unlocking = false
    @State private var preview: AnalystReport?

    private var signedIn: Bool { account.signedIn && account.entry == .account }
    private var busy: Bool { operation != nil || wallet.busy || unlocking }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Brand.Space.lg) {
                if let issue = wallet.issue {
                    Label(message(issue), systemImage: "info.circle").font(.callout)
                        .foregroundStyle(Brand.accent).analystCard()
                }
                if signedIn && scanning {
                    VStack(alignment: .leading, spacing: Brand.Space.md) {
                        Text(unlocking ? LocalizedStringKey("analyst.saving") : "analyst.running")
                            .font(Brand.TypeStyle.section)
                        ProgressView(value: progress).tint(Brand.action)
                        Text("analyst.foreground").analystNote()
                        if !unlocking { Button("analyst.cancel", role: .cancel) { operation?.cancel() } }
                    }.analystCard()
                } else if signedIn, let preview, let review = preview.shuttle {
                    partialReport(preview, review: review)
                } else if signedIn, let frame, let clip {
                    CourtSetupView(clip: clip, duration: duration, frame: frame,
                                   setup: $setup, confirmed: $confirmed, unlimited: wallet.access?.hasUnlimitedAccess == true)
                    Button("analyst.start") { analyze(clip) }
                        .buttonStyle(BCRButtonStyle(.important))
                        .disabled(busy || !confirmed || CourtMap(setup.corners) == nil)
                    Button("analyst.cancel") { clearClip() }.buttonStyle(BCRButtonStyle(.secondary))
                } else {
                    introduction
                    if signedIn { accessPanel } else {
                        Button("me.signin") { account.showWelcome() }.buttonStyle(BCRButtonStyle(.important))
                    }
                    if let sample = Self.sample {
                        Button { open(sample, sample: true) } label: {
                            HStack(spacing: Brand.Space.md) {
                                Image(systemName: "chart.bar.xaxis").foregroundStyle(Brand.action).font(.title2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("analyst.sample").font(.headline)
                                    Text("analyst.sample.detail").analystNote()
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Brand.soft)
                            }.analystCard()
                        }.buttonStyle(.plain).disabled(busy)
                    }
                    if !signedIn {
                        if AnalystAPI.offersVisible {
                            VStack(alignment: .leading, spacing: Brand.Space.md) {
                                subscriptionOffers
                                offer(AnalystWallet.single, title: "analyst.single", detail: "analyst.single.info")
                            }
                        }
                    } else if let state = wallet.access, !state.unlimited,
                              state.member || AnalystAPI.offersVisible { plans(state) }
                    if signedIn { history }
                    Label("analyst.privacy", systemImage: "lock.shield").analystNote()
                }
            }
            .padding(Brand.Space.lg)
        }
        .bcrPushedScreen("analyst.title")
        .navigationBarBackButtonHidden(unlocking)
        .navigationDestination(isPresented: $showReport) {
            if let report {
                AnalystReportView(report: report, clip: clip, sample: demo, trajectory: trajectory) { try wallet.save($0) }
            }
        }
        .onChange(of: showReport) { _, visible in
            if !visible { clearClip(); report = nil }
        }
        .onChange(of: wallet.access?.token) { old, new in
            if old != nil && old != new { clearClip() }
        }
        .onChange(of: signedIn) { _, active in
            if !active { operation?.cancel(); clearClip() }
        }
        .onChange(of: selection) { _, item in if let item { load(item) } }
        .onDisappear { if !unlocking { operation?.cancel() } }
        .refreshable {
            if signedIn && !busy && clip == nil { await wallet.connect() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && signedIn && !busy && clip == nil && !showReport {
                Task { await wallet.connect() }
            }
        }
        .task(id: signedIn) {
            if signedIn {
                await wallet.connect()
                await wallet.listen()
            }
        }
        .confirmationDialog("analyst.delete.confirm", isPresented: Binding(
            get: { deleteReport != nil }, set: { if !$0 { deleteReport = nil } }
        ), presenting: deleteReport) { entry in
            Button("analyst.delete", role: .destructive) {
                do { try wallet.save(entry, remove: true) } catch { wallet.issue = .unavailable }
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: Brand.Space.sm) {
            Label("analyst.video", systemImage: "figure.badminton")
                .font(Brand.TypeStyle.eyebrow).textCase(.uppercase).tracking(1)
            Text(signedIn ? LocalizedStringKey("analyst.headline") : "analyst.guest.headline")
                .font(Brand.TypeStyle.screenDisplay).textCase(.uppercase)
            Group {
                if !signedIn { Text("analyst.guest.detail") }
                else if wallet.access?.hasUnlimitedAccess == true { Text("analyst.exempt.detail") }
                else if wallet.access?.free == false || wallet.access?.member == true { Text("analyst.paid.detail") }
                else { Text("analyst.description") }
            }.font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Brand.Space.xl)
        .background(Brand.heroGradient.overlay(alignment: .trailing) {
            BCRCourtMotif(opacity: 0.12, width: 175).offset(x: 60)
        })
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .foregroundStyle(Brand.white)
    }

    @ViewBuilder private var accessPanel: some View {
        if busy {
            ProgressView("analyst.wait").frame(maxWidth:.infinity)
            if operation != nil { Button("analyst.cancel") { operation?.cancel() } }
        } else if let pending = wallet.archive.pending {
            Button("analyst.recover") { operation = Task { await finish(pending); operation = nil } }
                .buttonStyle(BCRButtonStyle(.important))
        } else if let state = wallet.access {
            if state.available {
                if state.unlimited { Label("analyst.unlimited",systemImage:"infinity") }
                else if state.hasAllowance { Label("analyst.active",systemImage:"checkmark.seal.fill") }
                else if state.free { Label("analyst.free",systemImage:"gift") }
                else { Text("analyst.credits \(state.credits)") }
                PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
                    Label("analyst.choose", systemImage:"video.badge.plus")
                }.buttonStyle(BCRButtonStyle(.important))
                Text("analyst.film").analystNote()
            } else {
                Text("analyst.used").font(.headline)
            }
        } else {
            Button("analyst.retry") { Task { await wallet.connect() } }.buttonStyle(BCRButtonStyle(.secondary))
        }
    }

    private func plans(_ state: AnalystAccess) -> some View {
        VStack(alignment: .leading, spacing: Brand.Space.md) {
            if state.member {
                Label(state.plan == "coach" ? LocalizedStringKey("analyst.coach") : "analyst.monthly",
                      systemImage: "checkmark.seal.fill")
                    .font(Brand.TypeStyle.sectionDisplay).foregroundStyle(Brand.gain)
                if state.plan == "coach" {
                    Text("analyst.premium.included").font(.callout)
                } else {
                    let remaining = min(5, max(0, state.remaining ?? 0))
                    Text("analyst.balance \(remaining)").font(Brand.TypeStyle.section)
                    ProgressView(value: Double(remaining), total: 5).tint(Brand.gain)
                    Text("analyst.period").analystNote()
                }
                if let date = state.expiration {
                    let formatted = date.formatted(date: .long, time: .omitted)
                    if state.ending == true { Text("analyst.ends \(formatted)").analystNote() }
                    else { Text("analyst.valid \(formatted)").analystNote() }
                }
                if state.webMember == true { Text("analyst.web.active").analystNote() }
            }
            if state.webPending == true || (!state.member && state.webBlocked == true) {
                Text("analyst.web.pending").font(.callout)
                Button("analyst.retry") { Task { await wallet.connect() } }.disabled(busy)
            } else if !state.member || (state.plan == "monthly" && !state.hasAllowance) {
                if !state.member { subscriptionOffers }
                offer(AnalystWallet.single, title: "analyst.single", detail: "analyst.single.info")
                if !state.member { Text("analyst.renewal").analystNote() }
                if let privacy = AnalystAPI.privacy {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Brand.Space.lg) { legalLinks(privacy) }
                        VStack(alignment: .leading) { legalLinks(privacy) }
                    }
                }
                if !state.store {
                    Text("analyst.soon").analystNote()
                } else if !busy && wallet.products.isEmpty {
                    Text("analyst.premium.unavailable").analystNote()
                    Button("analyst.retry") { Task { await wallet.connect() } }
                }
            }
            if state.managedByApple {
                Link("analyst.manage", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            }
            if state.store {
                Button("analyst.restore") { Task { await wallet.buy(nil) } }.disabled(busy)
            }
        }
    }

    @ViewBuilder private var subscriptionOffers: some View {
        offer(AnalystWallet.monthly, title: "analyst.monthly", detail: "analyst.monthly.info")
        offer(AnalystWallet.coach, title: "analyst.coach", detail: "analyst.coach.info")
    }

    private func offer(_ id: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        let single = id == AnalystWallet.single
        let benefits: [LocalizedStringKey] = single
            ? ["plan.one", "plan.shots", "plan.replay", "plan.saved"]
            : id == AnalystWallet.monthly
                ? ["plan.five", "plan.all", "plan.reset", "plan.extra"]
                : ["plan.unlimited", "plan.all", "plan.keep", "plan.everyone"]
        let product = wallet.products.first(where: { $0.id == id })
        let price = Decimal(AnalystWallet.prices[id] ?? 0) / 100
        return VStack(alignment: .leading, spacing: Brand.Space.lg) {
            Text(title).font(.title2.weight(.semibold))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { rate(product, price, single: single) }
                VStack(alignment: .leading) { rate(product, price, single: single) }
            }
            Text(detail).foregroundStyle(Brand.soft)
            ForEach(benefits.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: Brand.Space.md) {
                    Image(systemName: "checkmark").foregroundStyle(Brand.gain).accessibilityHidden(true)
                    Text(benefits[index])
                }
            }
            if signedIn, let product {
                Divider()
                Button { Task { await wallet.buy(product) } } label: {
                    Group {
                        if single { Text("analyst.price \(product.displayPrice)") }
                        else { Text("analyst.price.month \(product.displayPrice)") }
                    }.font(.headline).frame(maxWidth: .infinity, minHeight: Brand.hitSize)
                        .foregroundStyle(Brand.night).background(Brand.white, in: RoundedRectangle(cornerRadius: Brand.controlRadius))
                }.buttonStyle(.plain).disabled(busy)
            } else if !signedIn {
                Divider()
                Button("me.signin") { account.showWelcome() }.buttonStyle(BCRButtonStyle(.secondary))
            } else if wallet.access?.store == true && !busy {
                Text("analyst.unavailablePlan").analystNote()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(Brand.Space.xl).background(Brand.night)
            .overlay(RoundedRectangle(cornerRadius: Brand.radius).strokeBorder(Brand.hairline))
    }

    /// Prix d'Apple dès qu'il est connu, tarif canadien sinon. Hors Canada, displayPrice porte déjà sa devise.
    @ViewBuilder private func rate(_ product: Product?, _ price: Decimal, single: Bool) -> some View {
        Group {
            if let product, product.priceFormatStyle.currencyCode != "CAD" { Text(product.displayPrice) }
            else { Text(product?.price ?? price, format: .currency(code: "CAD").presentation(.narrow)) }
        }.font(.largeTitle.weight(.semibold)).fixedSize(horizontal: true, vertical: false)
        if product == nil || product?.priceFormatStyle.currencyCode == "CAD" {
            Text(single ? LocalizedStringKey("plan.cad") : "plan.cad.month").foregroundStyle(Brand.soft)
        }
    }

    @ViewBuilder private func legalLinks(_ privacy: URL) -> some View {
        Link("analyst.terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
        Link("analyst.policy", destination: privacy)
    }

    @ViewBuilder private var history: some View {
        if !wallet.archive.reports.isEmpty {
            Text("analyst.history").font(Brand.TypeStyle.section)
            ForEach(wallet.archive.reports) { entry in
                HStack {
                    Button { open(entry) } label: {
                        VStack(alignment:.leading,spacing:4) {
                            Text(entry.date.formatted(date:.abbreviated,time:.shortened)).font(.headline)
                            HStack {
                                Text(entry.doubles ? LocalizedStringKey("analyst.doubles") : "analyst.singles")
                                Text(entry.duration.clockLabel)
                            }.analystNote()
                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { deleteReport = entry } label: {
                        Image(systemName:"trash").frame(width:44,height:44)
                    }.accessibilityLabel("analyst.delete")
                }.analystCard().disabled(busy)
            }
        }
    }

    private static let sample: AnalystReport? = {
        guard let url = Bundle.main.url(forResource:"AnalystSample",withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(AnalystReport.self,from:data)
    }()

    private func open(_ result: AnalystReport, sample: Bool = false) {
        demo = sample
        // Un rapport rouvert retrouve la trajectoire du volant enregistrée avec lui.
        if !sample && trajectory.isEmpty { trajectory = wallet.track(for: result.id) }
        report = result
        showReport = true
    }

    private func clearClip() {
        preview = nil
        selection = nil
        frame = nil
        clip = nil
        trajectory = []
        setup = AnalystSetup()
        confirmed = false
    }

    private func load(_ item: PhotosPickerItem) {
        wallet.issue = nil
        operation = Task {
            defer { operation = nil; selection = nil }
            do {
                guard let movie = try await item.loadTransferable(type:AnalystClip.self) else {
                    throw AnalystError.unreadable
                }
                let preview = try await AnalystVideo.preview(movie.url)
                let corners = await Task.detached(priority:.userInitiated) { AnalystCourtLines.detect(preview.0) }.value
                try Task.checkCancellation()
                if let corners {
                    setup.corners = corners
                    confirmed = true
                }
                clip = movie
                frame = UIImage(cgImage:preview.0)
                duration = preview.1
            } catch { if !Task.isCancelled { wallet.issue = .unreadable } }
        }
    }

    private func analyze(_ movie: AnalystClip) {
        guard signedIn, let owner = wallet.access?.token else { return }
        wallet.issue = nil
        progress = 0
        scanning = true
        operation = Task {
            defer { operation = nil; scanning = false }
            do {
                let result = try await AnalystVideo.analyze(url:movie.url,setup:setup,trajectory:{ dots in
                    await MainActor.run { trajectory = dots }
                }) { fraction in
                    await MainActor.run { progress = fraction }
                }
                try Task.checkCancellation()
                guard signedIn, let access = wallet.access, access.token == owner else { throw AnalystError.account }
                progress = 1
                if result.requiresConfirmation(for:access) {
                    // Rien dans l’archive ni dans la file de débit avant confirmation.
                    preview = result
                } else {
                    await finish(result)
                }
            } catch { if !Task.isCancelled { wallet.issue = error as? AnalystError ?? .unreadable } }
        }
    }

    private func partialReport(_ result: AnalystReport, review: ShuttleReview) -> some View {
        let counts = AnalystRallyHighlights(review, opponent:false)
        return VStack(alignment:.leading, spacing:Brand.Space.md) {
            Label("analyst.preview.title", systemImage:"video.badge.checkmark")
                .font(Brand.TypeStyle.section).foregroundStyle(Brand.accent)
            Text("analyst.preview.found \(counts.rallies)").font(.headline)
            Text(review.lowCamera == true ? LocalizedStringKey("analyst.low.detail") : "analyst.preview.detail").analystNote()
            Button("analyst.preview.open") {
                guard !busy, preview?.id == result.id else { return }
                preview = nil
                scanning = true
                operation = Task {
                    defer { scanning = false; operation = nil }
                    guard !Task.isCancelled, signedIn else { return }
                    await finish(result)
                }
            }.buttonStyle(BCRButtonStyle(.important))
            Button("analyst.preview.adjust") {
                preview = nil
                trajectory = []
                confirmed = false
            }.buttonStyle(BCRButtonStyle(.secondary))
            Button("analyst.cancel", role:.cancel) { clearClip() }
                .buttonStyle(BCRButtonStyle(.secondary))
        }.analystCard().disabled(busy)
    }

    private func finish(_ result: AnalystReport) async {
        unlocking = true
        wallet.issue = nil
        defer { unlocking = false }
        do {
            try await wallet.unlock(result)
            wallet.saveTrack(trajectory, for: result.id)
            open(result)
        }
        catch {
            clearClip()
            wallet.issue = error as? AnalystError ?? .unavailable
        }
    }

    private func message(_ issue: AnalystError) -> LocalizedStringKey {
        switch issue {
        case .account: "analyst.account"
        case .exhausted: "analyst.used"
        case .unavailable: "analyst.unavailable"
        case .shuttleLost: "analyst.shuttle.lost"
        case .insufficient: "analyst.insufficient"
        case .unreadable: "analyst.unreadable"
        case .verification: "analyst.verification"
        case .pending: "analyst.pending"
        }
    }
}

private struct CourtSetupView: View {
    let clip: AnalystClip
    let duration: Double
    let frame: UIImage
    @Binding var setup: AnalystSetup
    @Binding var confirmed: Bool
    let unlimited: Bool
    @State private var time = 0.0
    @State private var still: UIImage?
    @State private var selectedTime = 0.0
    /// Instant de l'image réellement affichée sous les coins.
    @State private var shownTime = 0.0
    /// Marge autour de l'image, pour un coin du terrain coupé par le cadrage.
    private let margin = 0.15
    /// Connu dès que le terrain est placé, donc avant le calcul et avant tout débit.
    private var low: Bool {
        LowCamera.applies(corners:setup.corners,aspect:frame.size.width/max(1,frame.size.height))
    }

    var body: some View {
        VStack(alignment:.leading,spacing:Brand.Space.md) {
            Text("analyst.corners").font(Brand.TypeStyle.section)
            Text("analyst.corners.info").analystNote()
            courtImage
            Button { editingCourt = true } label: {
                Label("coach.enlarge",systemImage:"arrow.up.left.and.arrow.down.right")
            }
            .fullScreenCover(isPresented:$editingCourt) {
                VStack {
                    HStack {
                        Button { zoom = zoom == 1 ? 2 : 1 } label: {
                            Label(zoom == 1 ? "2×" : "1×",systemImage:"plus.magnifyingglass")
                        }
                        Spacer()
                        Button("coach.done") { editingCourt = false }.bold()
                    }.padding()
                    GeometryReader { proxy in
                        let image = still ?? frame
                        let ratio = image.size.width / max(1,image.size.height)
                        let width = max(1,min(proxy.size.width-48,(proxy.size.height-48)*ratio))*zoom
                        ScrollView([.horizontal,.vertical]) {
                            courtImage.frame(width:width).padding(24)
                                .frame(minWidth:proxy.size.width,minHeight:proxy.size.height)
                        }
                    }
                    Text("coach.zoomHelp").font(.caption).padding()
                }
            }
            HStack {
                Text(time.clockLabel).monospacedDigit()
                Slider(value:$time, in:0...max(0.1,duration-0.1),onEditingChanged:{ active in
                    if !active { selectedTime = time }
                }).accessibilityLabel("analyst.seek")
                Text(duration.clockLabel).monospacedDigit()
            }.font(.caption)
            Picker("analyst.discipline",selection:$setup.doubles) {
                Text("analyst.singles").tag(false)
                Text("analyst.doubles").tag(true)
            }.pickerStyle(.segmented)
            Text("analyst.side").font(.headline)
            Picker("analyst.side",selection:$setup.near) {
                Text("analyst.near").tag(true)
                Text("analyst.far").tag(false)
            }.pickerStyle(.segmented)
            DisclosureGroup("analyst.changes") {
                VStack(alignment:.leading) {
                    Text("analyst.changes.info").analystNote()
                    Button("analyst.addChange \(time.clockLabel)") {
                        setup.changes.append(time)
                        setup.changes.sort()
                    }.disabled(time < 1 || duration-time < 1 || setup.changes.contains { abs($0-time) < 1 })
                    ForEach(setup.changes,id:\.self) { t in
                        Button { setup.changes.removeAll { $0 == t } } label: {
                            Label(t.clockLabel, systemImage:"minus.circle")
                        }
                    }
                }.padding(.vertical)
            }
            if CourtMap(setup.corners) == nil {
                Text("analyst.invalid").foregroundStyle(Brand.accent)
            } else {
                if low {
                    VStack(alignment:.leading,spacing:4) {
                        Label("analyst.low.title",systemImage:"exclamationmark.triangle.fill")
                            .font(.headline).foregroundStyle(Brand.accent)
                        Text("analyst.low.detail").analystNote()
                    }.accessibilityElement(children:.combine).accessibilityIdentifier("analyst.low")
                }
                Toggle("analyst.confirm",isOn:$confirmed).tint(Brand.action)
            }
            if !unlimited { Text("analyst.charge").analystNote() }
        }
        .task(id:selectedTime) {
            if let preview = try? await AnalystVideo.preview(clip.url,at:selectedTime), !Task.isCancelled {
                still = UIImage(cgImage:preview.0)
                shownTime = selectedTime
            }
        }
    }

    @State private var editingCourt = false
    @State private var zoom: CGFloat = 2
    private var courtImage: some View {
            let image = still ?? frame
            return Brand.raised
                .aspectRatio(image.size.width / max(1,image.size.height),contentMode:.fit)
                .overlay {
                    GeometryReader { proxy in
                        let w = proxy.size.width/(1+2*margin), h = proxy.size.height/(1+2*margin)
                        let dots = setup.corners.map { CGPoint(x:($0.x+margin)*w, y:($0.y+margin)*h) }
                        Image(uiImage:image).resizable().frame(width:w,height:h)
                            .position(x:proxy.size.width/2,y:proxy.size.height/2)
                        Path { path in path.addLines(dots); path.closeSubpath() }
                            .stroke(Brand.white,style:StrokeStyle(lineWidth:2,dash:[5,3]))
                        ForEach(0..<4, id:\.self) { i in
                            Text("\(i+1)").font(.caption.bold())
                                .frame(width:24,height:24).background(Brand.action,in:Circle())
                                .overlay(Circle().stroke(Brand.white,lineWidth:2))
                                .frame(width:44,height:44).contentShape(Rectangle())
                                .position(dots[i])
                                .highPriorityGesture(DragGesture(minimumDistance:0,coordinateSpace:.named("court")).onChanged { drag in
                                    place(i,FloorPoint(drag.location.x/w-margin,drag.location.y/h-margin))
                                })
                                .accessibilityLabel("analyst.corner \(i+1)")
                                .accessibilityAction(named:Text("analyst.left")) { nudge(i,-0.005,0) }
                                .accessibilityAction(named:Text("analyst.right")) { nudge(i,0.005,0) }
                                .accessibilityAction(named:Text("analyst.up")) { nudge(i,0,-0.005) }
                                .accessibilityAction(named:Text("analyst.down")) { nudge(i,0,0.005) }
                        }
                    }.coordinateSpace(name:"court")
                }
                .padding(.vertical, Brand.Space.sm)
    }

    private func nudge(_ i: Int, _ dx: Double, _ dy: Double) {
        place(i,setup.corners[i]+FloorPoint(dx,dy))
    }

    private func place(_ i: Int, _ point: FloorPoint) {
        setup.corners[i] = simd_clamp(point,FloorPoint(repeating:-margin),FloorPoint(repeating:1+margin))
        setup.reference = shownTime
        confirmed = false
    }
}
