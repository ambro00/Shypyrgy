import SwiftUI
import AppKit

@main struct ShypyrgyApp: App {
    @StateObject private var engine = AuditEngine()
    @AppStorage("appLanguage") private var appLanguage = "en"
    var body: some Scene {
        WindowGroup {
            MainView().environmentObject(engine).environment(\.locale, Locale(identifier: appLanguage)).tint(ShypyrgyPalette.teal).frame(minWidth: 980, minHeight: 680)
        }
        .windowStyle(.titleBar)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case overview = "Overview", leftovers = "App Leftovers", quarantine = "Cleanup History", advanced = "Advanced"
    var id: String { rawValue }
    var symbol: String { switch self { case .overview: "square.grid.2x2"; case .leftovers: "sparkles"; case .quarantine: "clock.arrow.circlepath"; case .advanced: "slider.horizontal.3" } }
}
enum AdvancedPage: String, CaseIterable, Identifiable {
    case services = "Background services", applications = "Applications", findings = "All findings", reports = "Reports", settings = "Settings"
    var id: String { rawValue }
}

struct MainView: View {
    @EnvironmentObject private var engine: AuditEngine
    @AppStorage("appLanguage") private var appLanguage = "en"
    @State private var selection: AppTab = .overview
    @State private var error: String?
    @State private var reportNotice: String?
    var body: some View {
        ZStack {
            ShypyrgyBackdrop()
            NavigationSplitView {
                ShypyrgySidebar(selection: $selection, isScanning: engine.isScanning)
                    .navigationSplitViewColumnWidth(min: 224, ideal: 296, max: 320)
            } detail: {
                Group {
                    switch selection {
                    case .overview: DashboardView(onScan: doScan, onViewLeftovers: { selection = .leftovers })
                    case .leftovers: LeftoversView(onDeleteGroup: deleteGroup)
                    case .quarantine: CleanupHistoryView()
                    case .advanced: AdvancedView(onDelete: delete, notice: $reportNotice)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.clear.ignoresSafeArea())
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Picker("App language", selection: $appLanguage) {
                        Text("EN").tag("en")
                        Text("KG").tag("ky")
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 96).help("Choose app language")
                }
            }
            .background(Color.clear)
        }
        .tint(ShypyrgyPalette.teal)
        .alert("Shypyrgy", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        .overlay(alignment: .top) { if let reportNotice { Text(reportNotice).padding(12).background(.regularMaterial, in: Capsule()).padding(); } }
    }
    private func doScan() { Task { await engine.scan() } }
    private func delete(_ finding: AuditFinding) { do { try engine.deletePermanently(finding); Task { await engine.scan() } } catch { self.error = error.localizedDescription; Task { await engine.scan() } } }
    private func deleteGroup(_ findings: [AuditFinding]) {
        do { try engine.deleteGroup(findings); Task { await engine.scan() } }
        catch { self.error = error.localizedDescription; Task { await engine.scan() } }
    }
}

private struct ShypyrgySidebar: View {
    @Binding var selection: AppTab
    let isScanning: Bool
    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 26)
            ShypyrgyLogo().frame(width: 70, height: 70)
            Text("Shypyrgy").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(ShypyrgyPalette.primaryText).padding(.top, 8)
            Text("Mac App Cleanup").font(.system(size: 13, weight: .medium)).foregroundStyle(ShypyrgyPalette.secondaryText).padding(.top, 3)
            VStack(spacing: 8) {
                ForEach(AppTab.allCases) { tab in
                    Button { selection = tab } label: {
                        HStack(spacing: 13) {
                            Image(systemName: tab.symbol).font(.system(size: 18, weight: .medium)).frame(width: 24)
                            Text(LocalizedStringKey(tab.rawValue)).font(.system(size: 15, weight: selection == tab ? .semibold : .medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(selection == tab ? ShypyrgyPalette.warmIvory : ShypyrgyPalette.secondaryText)
                        .padding(.horizontal, 14).frame(height: 46)
                        .background {
                            if selection == tab {
                                RoundedRectangle(cornerRadius: 13).fill(LinearGradient(colors: [ShypyrgyPalette.teal, ShypyrgyPalette.lightTeal.opacity(0.78)], startPoint: .leading, endPoint: .trailing))
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.top, 30)
            Rectangle().fill(ShypyrgyPalette.lightTeal.opacity(0.20)).frame(height: 1).padding(.horizontal, 20).padding(.top, 20)
            Spacer(minLength: 12)
            VStack(spacing: 5) {
                MountainMark().frame(width: 64, height: 20)
                Text("Kyrgyz-inspired").font(.system(size: 12, weight: .medium)).foregroundStyle(ShypyrgyPalette.secondaryText)
                HStack(spacing: 6) {
                    Circle().fill(isScanning ? ShypyrgyPalette.lightGold : ShypyrgyPalette.lightTeal).frame(width: 6, height: 6)
                    Text(LocalizedStringKey(isScanning ? "Finding leftovers…" : "Private on this Mac")).font(.system(size: 11)).foregroundStyle(ShypyrgyPalette.mutedText)
                }
            }
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Rectangle().fill(.ultraThinMaterial).overlay(ShypyrgyPalette.sidebar.opacity(0.50)) }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var engine: AuditEngine
    @Environment(\.locale) private var locale
    var onScan: () -> Void
    var onViewLeftovers: () -> Void
    private var apps: Int { engine.findings.filter { $0.kind == .application }.count }
    private var orphan: Int { engine.findings.filter { engine.canDeletePermanently($0) }.count }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ZStack {
                    LandscapeHeaderIllustration().frame(height: 194).allowsHitTesting(false)
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Shypyrgy").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(ShypyrgyPalette.primaryText)
                            Text("Mac App Cleanup").font(.system(size: 18, weight: .medium)).foregroundStyle(ShypyrgyPalette.secondaryText)
                            if let lastScan = engine.lastScan {
                                Text("Last scan: \(localizedDate(lastScan))").font(.system(size: 13)).foregroundStyle(ShypyrgyPalette.secondaryText).padding(.top, 4)
                            } else {
                                Text("A careful way to tidy up after apps you’ve removed.").font(.system(size: 13)).foregroundStyle(ShypyrgyPalette.secondaryText).padding(.top, 4)
                            }
                        }
                        Spacer(minLength: 20)
                        Button(action: onScan) {
                            Label(LocalizedStringKey(engine.isScanning ? "Scanning…" : "Scan for leftovers"), systemImage: "sparkles")
                                .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 15).padding(.vertical, 10)
                        }
                        .buttonStyle(TealGradientButtonStyle()).disabled(engine.isScanning)
                    }
                    .padding(.horizontal, 28).padding(.top, 24)
                }
                StatusCard(orphanCount: orphan, onViewLeftovers: onViewLeftovers)
                HStack(spacing: 16) {
                    MetricCard(title: "Applications checked", value: apps, symbol: .gold)
                    MetricCard(title: "Confirmed leftovers", value: orphan, symbol: .burgundy)
                }
                HStack(alignment: .top, spacing: 18) {
                    RecentScanCard(snapshot: engine.scanHistory.first)
                    CleanupHistoryCard(items: Array(engine.cleanupHistory.prefix(3)))
                }
                if engine.isScanning { ProgressView("Checking apps and their background helpers…").progressViewStyle(.linear).tint(ShypyrgyPalette.teal) }
            }
            .padding(.horizontal, 28).padding(.top, 10).padding(.bottom, 24)
            .frame(maxWidth: 1280, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(Color.clear)
    }
    private func localizedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct StatusCard: View {
    let orphanCount: Int
    let onViewLeftovers: () -> Void
    var body: some View {
        HStack(spacing: 22) {
            StatusBadge().frame(width: 84, height: 84)
            Rectangle().fill(ShypyrgyPalette.lightTeal.opacity(0.32)).frame(width: 1, height: 62)
            VStack(alignment: .leading, spacing: 7) {
                if orphanCount == 0 {
                    Text("Your Mac is looking tidy").font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(ShypyrgyPalette.primaryText)
                } else {
                    HStack(spacing: 6) {
                        Text(orphanCount.formatted())
                        Text(orphanCount == 1 ? "app leftover found" : "app leftovers found")
                    }.font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(ShypyrgyPalette.primaryText)
                }
                Text("We only show items with clear evidence that their app has been removed. Anything uncertain stays out of the clean-up list.")
                    .font(.system(size: 13)).foregroundStyle(ShypyrgyPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button { onViewLeftovers() } label: { Label("Review leftovers", systemImage: "arrow.right") }
                .buttonStyle(GoldOutlineButtonStyle()).disabled(orphanCount == 0)
        }
        .padding(.horizontal, 25).padding(.vertical, 17).frame(minHeight: 126)
        .background {
            RoundedRectangle(cornerRadius: 19).fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 19).fill(LinearGradient(colors: [ShypyrgyPalette.statusTop.opacity(0.44), ShypyrgyPalette.statusBottom.opacity(0.32)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}

private struct MetricCard: View {
    enum OrnamentColor { case gold, burgundy }
    let title: LocalizedStringKey
    let value: Int
    let symbol: OrnamentColor
    private var accent: Color { symbol == .gold ? ShypyrgyPalette.gold : ShypyrgyPalette.burgundy }
    var body: some View {
        HStack(spacing: 20) {
            KochkorFlower().stroke(accent, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)").font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(ShypyrgyPalette.primaryText)
                Text(title).font(.system(size: 14)).foregroundStyle(ShypyrgyPalette.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).frame(maxWidth: .infinity, minHeight: 102, alignment: .leading)
        .background(GlassSurface(tint: ShypyrgyPalette.cardSurface, cornerRadius: 19))
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }
}

private struct RecentScanCard: View {
    let snapshot: ScanSnapshot?
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("Recent scan", systemImage: "clock").font(.system(size: 16, weight: .semibold)).foregroundStyle(ShypyrgyPalette.primaryText)
            if let snapshot {
                HStack(spacing: 5) { Text(snapshot.findings.count.formatted()); Text("components examined") }.font(.system(size: 18, weight: .semibold)).foregroundStyle(ShypyrgyPalette.primaryText)
                Text(localizedDate(snapshot.date)).font(.system(size: 14)).foregroundStyle(ShypyrgyPalette.secondaryText)
                HStack(spacing: 4) {
                    Text(snapshot.applicationCount.formatted()); Text("applications"); Text("·")
                    Text(snapshot.agentCount.formatted()); Text("agents"); Text("·")
                    Text(snapshot.daemonCount.formatted()); Text("daemons"); Text("·")
                    Text(snapshot.backgroundCount.formatted()); Text("BTM records")
                }.font(.system(size: 11)).foregroundStyle(ShypyrgyPalette.mutedText).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text("Run a scan to populate system findings.").font(.system(size: 14)).foregroundStyle(ShypyrgyPalette.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
        .background(GlassSurface(tint: ShypyrgyPalette.cardSurface, cornerRadius: 19))
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }
    private func localizedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct CleanupHistoryCard: View {
    let items: [CleanupRecord]
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("Cleanup history", systemImage: "archivebox").font(.system(size: 16, weight: .semibold)).foregroundStyle(ShypyrgyPalette.primaryText)
            if items.isEmpty {
                Text("No permanent cleanups yet.").font(.system(size: 14)).foregroundStyle(ShypyrgyPalette.secondaryText)
            } else {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(URL(fileURLWithPath: item.originalPath).lastPathComponent).font(.system(size: 14, weight: .medium)).foregroundStyle(ShypyrgyPalette.primaryText)
                        Text(item.deletedAt.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 11)).foregroundStyle(ShypyrgyPalette.mutedText)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
        .background(GlassSurface(tint: ShypyrgyPalette.cardSurface, cornerRadius: 19))
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }
}

struct FindingsView: View {
    @EnvironmentObject private var engine: AuditEngine
    let title: LocalizedStringKey; let filtered: [ComponentKind]?; let onDelete: (AuditFinding) -> Void
    @State private var selected: AuditFinding.ID?
    @State private var pendingDeletion: AuditFinding?
    private var rows: [AuditFinding] { engine.findings.filter { filtered == nil || filtered!.contains($0.kind) }.sorted { $0.riskScore > $1.riskScore } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { VStack(alignment: .leading) { Text(title).font(.largeTitle.bold()); Text("Evidence based · scan is read only · cleanup requires individual review").foregroundStyle(.secondary) }; Spacer(); Button { Task { await engine.scan() } } label: { Label("Scan", systemImage: "arrow.clockwise") }.disabled(engine.isScanning) }
            if rows.isEmpty { EmptyPanel(title: engine.findings.isEmpty ? LocalizedStringKey("No scan results") : LocalizedStringKey("No components"), message: engine.findings.isEmpty ? LocalizedStringKey("Start a system scan to discover components.") : LocalizedStringKey("Nothing matches this view."), symbol: "waveform.path.ecg") }
            else {
                Table(rows, selection: $selected) {
                    TableColumn("Name") { f in VStack(alignment: .leading) { Text(f.name).fontWeight(.medium); Text(f.identifier).font(.caption).foregroundStyle(.secondary).lineLimit(1) } }.width(min: 170)
                    TableColumn("App") { f in Text(ownerSummary(f)).font(.caption).lineLimit(1).help(ownerSummary(f)) }.width(min: 130)
                    TableColumn("Status") { f in Label(f.status.rawValue, systemImage: f.status == .healthy ? "checkmark.circle.fill" : (f.status == .protected ? "lock.fill" : "exclamationmark.triangle.fill")).foregroundStyle(color(for: f.status)) }.width(min: 140)
                    TableColumn("Risk") { f in Text("\(f.riskScore)").monospacedDigit() }.width(55)
                    TableColumn("Path") { f in Text(f.path).font(.caption.monospaced()).lineLimit(1).help(f.path) }.width(min: 260)
                }
                if let item = rows.first(where: { $0.id == selected }) {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 6) { Text(item.name).font(.headline); if let owner = item.parentApplication { Text("Owner: \(owner)").font(.caption).foregroundStyle(.secondary) } else { Text("No parent application matched").font(.caption).foregroundStyle(.secondary) }; Text("Executable: \(item.executableExists.map(String.init) ?? "Not applicable") · Signing: \(item.signingInfo)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled); Text("\(item.evidence.joined(separator: " · "))").font(.caption).textSelection(.enabled) }
                        Spacer(); if engine.canDeletePermanently(item) { Button("Delete permanently…") { pendingDeletion = item }.buttonStyle(.bordered).tint(.red) }
                    }.padding().background(GlassSurface(tint: ShypyrgyPalette.secondarySurface, cornerRadius: 10))
                }
            }
        }.padding(24)
        .confirmationDialog("Permanently delete this item?", item: $pendingDeletion, titleVisibility: .visible) { item in Button("Delete permanently", role: .destructive) { onDelete(item) }; Button("Cancel", role: .cancel) {} } message: { item in Text("\(item.path) will be permanently deleted and cannot be restored by Shypyrgy.") }
    }
    private func ownerSummary(_ item: AuditFinding) -> String {
        if let owner = item.parentApplication {
            if owner.hasPrefix("Former app: ") { return String(owner.dropFirst("Former app: ".count)) }
            let url = URL(fileURLWithPath: owner)
            return Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? url.deletingPathExtension().lastPathComponent
        }
        guard item.status == .reviewRequired || item.status == .orphanCandidate else { return "—" }
        let parts = item.identifier.split(separator: ".").map(String.init)
        let registries = Set(["com", "org", "net", "us", "co", "io", "app", "edu", "gov"])
        guard parts.count >= 3, registries.contains(parts[0].lowercased()) else { return "Unknown" }
        return "\(parts[1].capitalized) software (guess)"
    }
    private func color(for status: FindingStatus) -> Color { switch status { case .healthy: .green; case .protected: .secondary; case .orphanCandidate: .orange; case .reviewRequired: .yellow } }
}

struct LeftoverGroup: Identifiable {
    let id: String
    let name: String
    let rows: [AuditFinding]
}

struct LeftoversView: View {
    @EnvironmentObject private var engine: AuditEngine
    let onDeleteGroup: ([AuditFinding]) -> Void
    @State private var pendingGroup: LeftoverGroup?
    private var groups: [LeftoverGroup] {
        let likelyCandidates = engine.findings.filter { $0.status == .orphanCandidate && !$0.protectedComponent }
        let grouped = Dictionary(grouping: likelyCandidates) { groupName(for: $0) }
        return grouped.map { LeftoverGroup(id: $0.key, name: $0.key, rows: $0.value.sorted { $0.path < $1.path }) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("App Leftovers").font(.largeTitle.bold())
                    Text("Likely leftovers appear here. User files can be deleted permanently; supported system services ask for admin approval. Non-file records stay review-only.").foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await engine.scan() } } label: { Label(LocalizedStringKey(engine.isScanning ? "Scanning…" : "Scan Again"), systemImage: "arrow.clockwise") }.disabled(engine.isScanning)
            }
            if engine.isScanning {
                ProgressView("Checking installed apps and their background helpers…").progressViewStyle(.linear)
            } else if engine.findings.isEmpty {
                EmptyPanel(title: "Scan your Mac to look for leftovers", message: "Shypyrgy checks app helpers and related support folders. It never scans your personal documents.", symbol: "sparkles")
            } else if groups.isEmpty {
                EmptyPanel(title: "No likely app leftovers", message: "No likely leftover candidates were found. Less certain items remain in Advanced for review.", symbol: "checkmark.shield")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "app.dashed").font(.title2).foregroundStyle(.orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.name).font(.title3.bold())
                                        HStack(spacing: 4) { Text(group.rows.count.formatted()); Text(group.rows.count == 1 ? "likely leftover item" : "likely leftover items") }.font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    let cleanableCount = group.rows.filter { engine.canDeletePermanently($0) }.count
                                    if cleanableCount > 0 {
                                        Button { pendingGroup = group } label: {
                                            Label { HStack(spacing: 5) { Text("Delete"); Text(cleanableCount.formatted()) } } icon: { Image(systemName: "trash") }
                                        }.buttonStyle(.borderedProminent).tint(.red)
                                    }
                                }
                                ForEach(group.rows) { item in
                                    LeftoverRow(item: item)
                                }
                            }.padding(16).background(GlassSurface(tint: ShypyrgyPalette.cardSurface, cornerRadius: 14))
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                    }.padding(.bottom, 10)
                        .animation(.easeInOut(duration: 0.28), value: groups.map(\.id))
                }
            }
        }.padding(24)
        .confirmationDialog("Delete these leftovers permanently?", item: $pendingGroup, titleVisibility: .visible) { group in
            let cleanableRows = group.rows.filter { engine.canDeletePermanently($0) }
            if !cleanableRows.isEmpty {
                Button("Delete permanently", role: .destructive) { onDeleteGroup(cleanableRows) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { group in
            Text("The cleanable leftovers for \(group.name) will be permanently deleted. This cannot be undone.")
        }
    }
    private func groupName(for finding: AuditFinding) -> String {
        if let parent = finding.parentApplication {
            if parent.hasPrefix("Former app: ") { return String(parent.dropFirst("Former app: ".count)) }
            let url = URL(fileURLWithPath: parent)
            let bundle = Bundle(url: url)
            return (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? url.deletingPathExtension().lastPathComponent
        }
        let parts = finding.identifier.split(separator: ".").map(String.init)
        if parts.count >= 3, ["com", "org", "net"].contains(parts[0].lowercased()) {
            var product = parts.dropFirst(2).joined(separator: " ")
            let serviceSuffixes = ["Standalone", "Updater", "Daemon", "Agent", "Helper", "Service", "AutoUpdate", "LoginItem"]
            var changed = true
            while changed {
                changed = false
                for suffix in serviceSuffixes where product.lowercased().hasSuffix(suffix.lowercased()) {
                    product = String(product.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                    changed = true
                    break
                }
            }
            let publisher = parts[1].capitalized
            return "Former app (\(publisher)\(product.isEmpty ? "" : " \(product)"))"
        }
        return "Former app (\(finding.identifier))"
    }
}

private struct LeftoverRow: View {
    @EnvironmentObject private var engine: AuditEngine
    let item: AuditFinding
    private var iconName: String {
        switch item.kind {
        case .supportDirectory, .cache: return "folder"
        default: return "gearshape.2"
        }
    }
    private var evidenceText: String { item.evidence.first ?? "Related to a missing app" }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName).foregroundStyle(ShypyrgyPalette.secondaryText).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(ShypyrgyPalette.primaryText)
                Text(item.path).font(.system(size: 11, design: .monospaced)).foregroundStyle(ShypyrgyPalette.secondaryText).textSelection(.enabled).lineLimit(1).help(item.path)
                Text(evidenceText).font(.system(size: 10)).foregroundStyle(ShypyrgyPalette.mutedText)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text("Likely leftover").font(.system(size: 11)).foregroundStyle(ShypyrgyPalette.gold)
                if !engine.canDeletePermanently(item) {
                    Text(engine.deletionAvailability(for: item)).font(.system(size: 9)).foregroundStyle(ShypyrgyPalette.mutedText).multilineTextAlignment(.trailing).frame(maxWidth: 190)
                }
            }
        }
        .padding(10).background(GlassSurface(tint: ShypyrgyPalette.secondarySurface, cornerRadius: 9))
    }
}

struct AdvancedView: View {
    let onDelete: (AuditFinding) -> Void
    @Binding var notice: String?
    @State private var page: AdvancedPage = .findings
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Advanced").font(.largeTitle.bold()); Spacer(); Picker("Advanced view", selection: $page) { ForEach(AdvancedPage.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) } }.pickerStyle(.menu).frame(width: 230) }
            switch page {
            case .services: FindingsView(title: "Background Services", filtered: [.launchAgent, .launchDaemon, .backgroundRegistration, .helper], onDelete: onDelete)
            case .applications: FindingsView(title: "Applications", filtered: [.application], onDelete: onDelete)
            case .findings: FindingsView(title: "All system findings", filtered: nil, onDelete: onDelete)
            case .reports: ReportsView(notice: $notice)
            case .settings: SettingsView()
            }
        }.padding(20)
    }
}

struct CleanupHistoryView: View {
    @EnvironmentObject private var engine: AuditEngine
    @State private var error: String?
    @State private var selection: UUID?
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Cleanup History").font(.largeTitle.bold())
            Text("New cleanups permanently delete selected files. Only items from the older Quarantine feature can still be restored.").foregroundStyle(.secondary)
            if engine.cleanupHistory.isEmpty && engine.quarantined.isEmpty {
                EmptyPanel(title: "No cleanup history", message: "Permanently deleted items will be listed here.", symbol: "trash")
            } else {
                if !engine.cleanupHistory.isEmpty {
                    Text("Permanently deleted").font(.headline)
                    Table(engine.cleanupHistory) {
                        TableColumn("Item") { Text($0.name) }
                        TableColumn("Deleted") { Text($0.deletedAt.formatted(date: .abbreviated, time: .shortened)) }
                        TableColumn("Original path") { Text($0.originalPath).font(.caption.monospaced()).lineLimit(1) }
                    }
                }
                if !engine.quarantined.isEmpty {
                    Text("Recoverable items from older versions").font(.headline)
                    Table(engine.quarantined, selection: $selection) {
                        TableColumn("Item") { Text(URL(fileURLWithPath: $0.originalPath).lastPathComponent) }
                        TableColumn("Original path") { Text($0.originalPath).font(.caption.monospaced()).lineLimit(1) }
                        TableColumn("Moved") { Text($0.timestamp.formatted(date: .abbreviated, time: .shortened)) }
                    }
                    if let item = engine.quarantined.first(where: { $0.id == selection }) { HStack { Text(item.reason).font(.caption).foregroundStyle(.secondary).lineLimit(2); Spacer(); Button("Restore…") { do { try engine.restore(item); Task { await engine.scan() } } catch { self.error = error.localizedDescription } } } }
                }
            }
        }.padding(24).alert("Unable to complete action", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
    }
}

struct ReportsView: View {
    @EnvironmentObject private var engine: AuditEngine
    @Binding var notice: String?
    @State private var error: String?
    var body: some View { VStack(alignment: .leading, spacing: 16) { Text("Reports").font(.largeTitle.bold()); Text("Create local JSON and standalone HTML audit reports.").foregroundStyle(.secondary); Button(action: { do { let (json, html) = try engine.exportReports(); notice = "Saved reports in Application Support: \(json.lastPathComponent) and \(html.lastPathComponent)" } catch { self.error = error.localizedDescription } }) { Text("Generate Reports") }.buttonStyle(.borderedProminent); if let notice { Text(notice).font(.caption).textSelection(.enabled) }; Spacer() }.padding(28).alert("Report failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") } }
}
struct SettingsView: View {
    @AppStorage("cleanupMode") private var cleanupMode = "Review"
    @AppStorage("appLanguage") private var appLanguage = "en"
    private var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "1.2.0") (\(info["CFBundleVersion"] as? String ?? "4"))"
    }
    var body: some View { Form { Section("Language") { Picker("App language", selection: $appLanguage) { Text("English").tag("en"); Text("Кыргызча").tag("ky") }.pickerStyle(.segmented) }; Section("Cleanup") { Picker("Default mode", selection: $cleanupMode) { Text("Review").tag("Review") }; Text("Every cleanup requires an individual action. System paths and Apple components are protected.").font(.caption).foregroundStyle(.secondary) }; Section("Privacy") { Label("All discovery and reports stay on this Mac", systemImage: "lock.shield"); Label("No analytics or network requests", systemImage: "network.slash"); Label("Scanning does not request administrator privileges", systemImage: "person.crop.circle") }; Section("About") { LabeledContent("Version", value: appVersion); LabeledContent("Minimum macOS", value: "13.0") } }.formStyle(.grouped).scrollContentBackground(.hidden).padding(24).frame(maxWidth: 760, maxHeight: .infinity, alignment: .topLeading).background(Color.clear) }
}

struct EmptyPanel: View { let title: LocalizedStringKey; let message: LocalizedStringKey; let symbol: String; var body: some View { VStack(spacing: 9) { Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary); Text(title).font(.headline); Text(message).font(.callout).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity) } }

private enum ShypyrgyPalette {
    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        func nsColor(_ hex: UInt32) -> NSColor {
            NSColor(calibratedRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? nsColor(dark) : nsColor(light)
        })
    }
    static let background = adaptive(dark: 0x101816, light: 0xF2F0E9)
    static let sidebar = adaptive(dark: 0x17211F, light: 0xE8E5DC)
    static let surface = adaptive(dark: 0x1B2724, light: 0xF8F6EF)
    static let secondarySurface = adaptive(dark: 0x222C29, light: 0xEEECE4)
    static let cardSurface = adaptive(dark: 0x202A27, light: 0xFCFAF4)
    static let border = adaptive(dark: 0x385249, light: 0xD4D1C6)
    static let teal = adaptive(dark: 0x176B60, light: 0x176B60)
    static let lightTeal = adaptive(dark: 0x2A887A, light: 0x2A887A)
    static let gold = adaptive(dark: 0xC9A46A, light: 0xA77C3F)
    static let lightGold = adaptive(dark: 0xE3BF81, light: 0xB48A4D)
    static let burgundy = adaptive(dark: 0x81473F, light: 0x874B45)
    static let warmIvory = adaptive(dark: 0xF0E7D5, light: 0x252D29)
    static let primaryText = adaptive(dark: 0xF0E7D5, light: 0x252D29)
    static let secondaryText = adaptive(dark: 0xB8B7AC, light: 0x5D655D)
    static let mutedText = adaptive(dark: 0x858D83, light: 0x7A8178)
    static let statusTop = adaptive(dark: 0x193931, light: 0xE2EEE8)
    static let statusBottom = adaptive(dark: 0x172B27, light: 0xD8E8E1)
}

private struct GlassSurface: View {
    let tint: Color
    let cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).fill(tint.opacity(0.44)))
    }
}

private struct ShypyrgyBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(colors: [ShypyrgyPalette.background, ShypyrgyPalette.sidebar, ShypyrgyPalette.background], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(ShypyrgyPalette.lightTeal.opacity(0.16)).frame(width: geometry.size.width * 0.58).blur(radius: 110).offset(x: -geometry.size.width * 0.28, y: -geometry.size.height * 0.28)
                Circle().fill(ShypyrgyPalette.teal.opacity(0.14)).frame(width: geometry.size.width * 0.70).blur(radius: 130).offset(x: geometry.size.width * 0.35, y: geometry.size.height * 0.30)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct TealGradientButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(ShypyrgyPalette.warmIvory)
            .background(LinearGradient(colors: [ShypyrgyPalette.teal, ShypyrgyPalette.lightTeal], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: ShypyrgyPalette.teal.opacity(configuration.isPressed ? 0.08 : 0.2), radius: configuration.isPressed ? 2 : 8, y: 3)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

private struct GoldOutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(ShypyrgyPalette.warmIvory)
            .padding(.horizontal, 15).padding(.vertical, 9)
            .background(ShypyrgyPalette.statusTop.opacity(0.34), in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

private struct ShypyrgyLogo: View {
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "ShypyrgyLogo", withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct StatusBadge: View {
    var body: some View {
        ZStack {
            Circle().fill(.ultraThinMaterial).overlay(Circle().fill(ShypyrgyPalette.surface.opacity(0.45)))
            KochkorFlower().stroke(ShypyrgyPalette.lightGold, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).padding(16)
            Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(ShypyrgyPalette.lightGold)
        }
        .padding(6)
    }
}

private struct KochkorFlower: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX, cy = rect.midY, radius = min(rect.width, rect.height) * 0.42
        var path = Path()
        for index in 0..<4 {
            let angle = CGFloat(index) * .pi / 2
            let transform = CGAffineTransform(translationX: cx, y: cy).rotated(by: angle).translatedBy(x: -cx, y: -cy)
            var petal = Path()
            petal.move(to: CGPoint(x: cx, y: cy - radius * 0.16))
            petal.addQuadCurve(to: CGPoint(x: cx + radius * 0.45, y: cy - radius * 0.58), control: CGPoint(x: cx - radius * 0.48, y: cy - radius * 0.72))
            petal.addQuadCurve(to: CGPoint(x: cx, y: cy - radius), control: CGPoint(x: cx + radius * 0.95, y: cy - radius * 0.93))
            petal.addQuadCurve(to: CGPoint(x: cx - radius * 0.45, y: cy - radius * 0.58), control: CGPoint(x: cx - radius * 0.95, y: cy - radius * 0.93))
            petal.addQuadCurve(to: CGPoint(x: cx, y: cy - radius * 0.16), control: CGPoint(x: cx + radius * 0.48, y: cy - radius * 0.72))
            path.addPath(petal.applying(transform))
        }
        path.addEllipse(in: CGRect(x: cx - radius * 0.12, y: cy - radius * 0.12, width: radius * 0.24, height: radius * 0.24))
        return path
    }
}

private struct ShyrdakCornerOrnament: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: 2, y: h * 0.86))
        p.addCurve(to: CGPoint(x: w * 0.78, y: 2), control1: CGPoint(x: w * 0.16, y: h * 0.18), control2: CGPoint(x: w * 0.42, y: h * 0.08))
        p.addCurve(to: CGPoint(x: w * 0.55, y: h * 0.32), control1: CGPoint(x: w * 0.98, y: h * 0.07), control2: CGPoint(x: w * 0.83, y: h * 0.38))
        p.addCurve(to: CGPoint(x: w * 0.79, y: h * 0.30), control1: CGPoint(x: w * 0.46, y: h * 0.44), control2: CGPoint(x: w * 0.68, y: h * 0.48))
        p.addCurve(to: CGPoint(x: w * 0.68, y: h * 0.14), control1: CGPoint(x: w * 0.94, y: h * 0.15), control2: CGPoint(x: w * 0.82, y: h * 0.08))
        p.addCurve(to: CGPoint(x: w * 0.91, y: h * 0.57), control1: CGPoint(x: w * 0.55, y: h * 0.11), control2: CGPoint(x: w * 0.64, y: h * 0.66))
        p.addCurve(to: CGPoint(x: w * 0.34, y: h * 0.92), control1: CGPoint(x: w * 0.94, y: h * 0.88), control2: CGPoint(x: w * 0.55, y: h * 0.97))
        return p
    }
}

private struct KochkorMuyuzMotif: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX, cy = rect.midY, scale = min(rect.width, rect.height) * 0.46
        var p = Path()
        for i in 0..<4 {
            let angle = CGFloat(i) * .pi / 2
            let t = CGAffineTransform(translationX: cx, y: cy).rotated(by: angle).translatedBy(x: -cx, y: -cy)
            var horn = Path()
            horn.move(to: CGPoint(x: cx, y: cy - scale * 0.12))
            horn.addCurve(to: CGPoint(x: cx + scale * 0.48, y: cy - scale * 0.62), control1: CGPoint(x: cx - scale * 0.12, y: cy - scale * 0.85), control2: CGPoint(x: cx + scale * 0.60, y: cy - scale * 0.96))
            horn.addCurve(to: CGPoint(x: cx + scale * 0.66, y: cy - scale * 0.13), control1: CGPoint(x: cx + scale * 0.83, y: cy - scale * 0.54), control2: CGPoint(x: cx + scale * 0.89, y: cy - scale * 0.20))
            horn.addCurve(to: CGPoint(x: cx + scale * 0.27, y: cy - scale * 0.17), control1: CGPoint(x: cx + scale * 0.55, y: cy + scale * 0.04), control2: CGPoint(x: cx + scale * 0.26, y: cy + scale * 0.12))
            horn.addCurve(to: CGPoint(x: cx + scale * 0.49, y: cy - scale * 0.45), control1: CGPoint(x: cx + scale * 0.16, y: cy - scale * 0.39), control2: CGPoint(x: cx + scale * 0.51, y: cy - scale * 0.70))
            horn.addCurve(to: CGPoint(x: cx + scale * 0.18, y: cy - scale * 0.33), control1: CGPoint(x: cx + scale * 0.50, y: cy - scale * 0.18), control2: CGPoint(x: cx + scale * 0.14, y: cy - scale * 0.13))
            p.addPath(horn.applying(t))
        }
        return p
    }
}

private struct KyrgyzPatternDivider: View {
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let spacing: CGFloat = 19
                for index in 0..<Int(size.width / spacing) {
                    let x = CGFloat(index) * spacing
                    var motif = Path()
                    motif.move(to: CGPoint(x: x, y: size.height * 0.54))
                    motif.addCurve(to: CGPoint(x: x + spacing * 0.5, y: size.height * 0.18), control1: CGPoint(x: x + spacing * 0.12, y: 0), control2: CGPoint(x: x + spacing * 0.45, y: 0))
                    motif.addCurve(to: CGPoint(x: x + spacing, y: size.height * 0.54), control1: CGPoint(x: x + spacing * 0.55, y: size.height * 0.35), control2: CGPoint(x: x + spacing * 0.88, y: size.height * 0.35))
                    motif.addCurve(to: CGPoint(x: x + spacing * 0.5, y: size.height * 0.86), control1: CGPoint(x: x + spacing * 0.84, y: size.height), control2: CGPoint(x: x + spacing * 0.58, y: size.height))
                    motif.addCurve(to: CGPoint(x: x, y: size.height * 0.54), control1: CGPoint(x: x + spacing * 0.40, y: size.height * 0.52), control2: CGPoint(x: x + spacing * 0.11, y: size.height * 0.74))
                    context.stroke(motif, with: .color(ShypyrgyPalette.burgundy.opacity(0.74)), lineWidth: 1.4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MountainMark: View {
    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.move(to: CGPoint(x: size.width * 0.04, y: size.height * 0.88))
            line.addLine(to: CGPoint(x: size.width * 0.34, y: size.height * 0.35))
            line.addLine(to: CGPoint(x: size.width * 0.48, y: size.height * 0.62))
            line.addLine(to: CGPoint(x: size.width * 0.69, y: size.height * 0.12))
            line.addLine(to: CGPoint(x: size.width * 0.96, y: size.height * 0.88))
            context.stroke(line, with: .color(ShypyrgyPalette.gold), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            var snow = Path()
            snow.move(to: CGPoint(x: size.width * 0.60, y: size.height * 0.29))
            snow.addLine(to: CGPoint(x: size.width * 0.69, y: size.height * 0.12))
            snow.addLine(to: CGPoint(x: size.width * 0.78, y: size.height * 0.38))
            context.stroke(snow, with: .color(ShypyrgyPalette.warmIvory), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct MountainSilhouette: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func filled(_ points: [CGPoint], color: Color) {
                var path = Path()
                path.move(to: points[0])
                for point in points.dropFirst() { path.addLine(to: point) }
                path.addLine(to: CGPoint(x: w, y: h)); path.addLine(to: CGPoint(x: 0, y: h)); path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            filled([CGPoint(x: w * 0.28, y: h * 0.73), CGPoint(x: w * 0.42, y: h * 0.49), CGPoint(x: w * 0.50, y: h * 0.60), CGPoint(x: w * 0.63, y: h * 0.24), CGPoint(x: w * 0.76, y: h * 0.62), CGPoint(x: w * 0.88, y: h * 0.45), CGPoint(x: w, y: h * 0.74)], color: ShypyrgyPalette.lightTeal.opacity(0.12))
            filled([CGPoint(x: w * 0.35, y: h * 0.82), CGPoint(x: w * 0.52, y: h * 0.42), CGPoint(x: w * 0.60, y: h * 0.53), CGPoint(x: w * 0.70, y: h * 0.15), CGPoint(x: w * 0.88, y: h * 0.80), CGPoint(x: w, y: h * 0.64)], color: ShypyrgyPalette.teal.opacity(0.20))
            var snow = Path()
            snow.move(to: CGPoint(x: w * 0.65, y: h * 0.34)); snow.addLine(to: CGPoint(x: w * 0.70, y: h * 0.15)); snow.addLine(to: CGPoint(x: w * 0.76, y: h * 0.36)); snow.addLine(to: CGPoint(x: w * 0.72, y: h * 0.33)); snow.addLine(to: CGPoint(x: w * 0.70, y: h * 0.39)); snow.addLine(to: CGPoint(x: w * 0.68, y: h * 0.31)); snow.closeSubpath()
            context.fill(snow, with: .color(ShypyrgyPalette.lightGold.opacity(0.6)))
            var ground = Path(); ground.move(to: CGPoint(x: w * 0.48, y: h * 0.84)); ground.addCurve(to: CGPoint(x: w, y: h * 0.82), control1: CGPoint(x: w * 0.65, y: h * 0.78), control2: CGPoint(x: w * 0.86, y: h * 0.88))
            context.stroke(ground, with: .color(ShypyrgyPalette.gold.opacity(0.34)), lineWidth: 1.2)
        }
    }
}

private struct YurtIllustration: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let x = w * 0.12, y = h * 0.33, roofW = w * 0.76, wallH = h * 0.55
            var body = Path()
            body.move(to: CGPoint(x: x, y: y + h * 0.23)); body.addLine(to: CGPoint(x: x + roofW * 0.12, y: y)); body.addQuadCurve(to: CGPoint(x: x + roofW * 0.88, y: y), control: CGPoint(x: x + roofW * 0.5, y: y - h * 0.12)); body.addLine(to: CGPoint(x: x + roofW, y: y + h * 0.23)); body.addLine(to: CGPoint(x: x + roofW, y: y + wallH)); body.addLine(to: CGPoint(x: x, y: y + wallH)); body.closeSubpath()
            context.fill(body, with: .color(ShypyrgyPalette.gold.opacity(0.42)))
            context.stroke(body, with: .color(ShypyrgyPalette.lightGold.opacity(0.48)), lineWidth: 1.1)
            var roof = Path(); roof.move(to: CGPoint(x: x + roofW * 0.10, y: y + h * 0.22)); roof.addQuadCurve(to: CGPoint(x: x + roofW * 0.90, y: y + h * 0.22), control: CGPoint(x: x + roofW * 0.5, y: y - h * 0.02))
            context.stroke(roof, with: .color(ShypyrgyPalette.lightGold.opacity(0.55)), lineWidth: 1)
            for i in 1..<6 {
                let xx = x + roofW * CGFloat(i) / 6
                var lattice = Path(); lattice.move(to: CGPoint(x: xx, y: y + h * 0.23)); lattice.addLine(to: CGPoint(x: xx, y: y + wallH))
                context.stroke(lattice, with: .color(ShypyrgyPalette.lightGold.opacity(0.25)), lineWidth: 0.7)
            }
            var door = Path(); door.move(to: CGPoint(x: x + roofW * 0.42, y: y + wallH)); door.addLine(to: CGPoint(x: x + roofW * 0.42, y: y + wallH * 0.42)); door.addQuadCurve(to: CGPoint(x: x + roofW * 0.58, y: y + wallH * 0.42), control: CGPoint(x: x + roofW * 0.5, y: y + wallH * 0.28)); door.addLine(to: CGPoint(x: x + roofW * 0.58, y: y + wallH))
            context.stroke(door, with: .color(ShypyrgyPalette.secondarySurface), lineWidth: 1.2)
        }
    }
}

private struct LandscapeHeaderIllustration: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomTrailing) {
                MountainSilhouette()
                YurtIllustration().frame(width: min(geometry.size.width * 0.13, 142), height: 93).padding(.trailing, geometry.size.width * 0.28).padding(.bottom, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.7), location: 0.23), .init(color: .white, location: 0.58), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
        .accessibilityHidden(true)
    }
}

private struct BrandScanMark: View {
    let isScanning: Bool
    @State private var spinning = false
    var body: some View {
        ShypyrgyLogo()
            .overlay {
                if isScanning {
                    Circle().trim(from: 0.08, to: 0.78).stroke(ShypyrgyPalette.lightGold, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .padding(-4).rotationEffect(.degrees(spinning ? 360 : 0))
                        .animation(.linear(duration: 1.3).repeatForever(autoreverses: false), value: spinning)
                }
            }
            .scaleEffect(isScanning && spinning ? 1.025 : 1)
            .onAppear { spinning = isScanning }
            .onChange(of: isScanning) { spinning = $0 }
    }
}
