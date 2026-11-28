import Foundation
import AppKit
import CryptoKit
import Security
import Combine
import Darwin

private struct BTMEntry {
    var name: String
    var bundleID: String?
    var identifier: String?
    var parentIdentifier: String?
    var teamIdentifier: String?
    var developerName: String?
    var type: String?
    var path: String?
    var embeddedItemIdentifiers: [String]
}

@MainActor final class AuditEngine: ObservableObject {
    @Published var findings: [AuditFinding] = []
    @Published var applications: [URL] = []
    @Published var quarantined: [QuarantineRecord] = []
    @Published var cleanupHistory: [CleanupRecord] = []
    @Published var isScanning = false
    @Published var lastScan: Date?
    @Published var scanHistory: [ScanSnapshot] = []
    @Published var lastError: String?

    private let fm = FileManager.default
    // Keep the legacy data path so existing quarantine and scan history remain available after the rename.
    private var supportRoot: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacCleanup", isDirectory: true)
    }
    private var quarantineRoot: URL { supportRoot.appendingPathComponent("Quarantine", isDirectory: true) }
    private var manifestURL: URL { supportRoot.appendingPathComponent("quarantine.json") }
    private var cleanupHistoryURL: URL { supportRoot.appendingPathComponent("cleanup-history.json") }
    private var snapshotsURL: URL { supportRoot.appendingPathComponent("scans.json") }

    init() { loadState() }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true; lastError = nil
        defer { isScanning = false }
        let result = await Task.detached(priority: .userInitiated) { Self.performScan() }.value
        applications = result.apps
        findings = result.findings
        lastScan = Date()
        let snapshot = ScanSnapshot(schemaVersion: 2, date: lastScan!, findings: findings, applicationCount: result.apps.count,
                                    agentCount: result.agentCount, daemonCount: result.daemonCount, backgroundCount: result.backgroundCount)
        scanHistory.insert(snapshot, at: 0); scanHistory = Array(scanHistory.prefix(20)); saveState()
    }

    func canDeletePermanently(_ finding: AuditFinding) -> Bool {
        guard finding.status == .orphanCandidate, !finding.protectedComponent, finding.path.hasPrefix("/") else { return false }
        let source = URL(fileURLWithPath: finding.path).standardizedFileURL
        if isSystemLaunchService(finding, at: source) { return fm.fileExists(atPath: source.path) }
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
        guard source.path.hasPrefix(home.path + "/"), fm.fileExists(atPath: source.path) else { return false }
        let resolved = source.resolvingSymlinksInPath()
        guard resolved.path.hasPrefix(home.path + "/") else { return false }
        return fm.isWritableFile(atPath: source.deletingLastPathComponent().path)
    }

    func deletionAvailability(for finding: AuditFinding) -> String {
        guard finding.path != "BTM diagnostic record", FileManager.default.fileExists(atPath: finding.path) else {
            return "macOS background record only; there is no file to delete."
        }
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
        let source = URL(fileURLWithPath: finding.path).standardizedFileURL
        if isSystemLaunchService(finding, at: source) { return "Administrator approval is required to remove this system service." }
        guard source.path.hasPrefix(home.path + "/") else { return "Outside your home folder; system-wide items are left untouched." }
        guard fm.isWritableFile(atPath: source.deletingLastPathComponent().path) else { return "The containing folder is not writable by your account." }
        return "This item can’t be deleted safely."
    }

    private func isSystemLaunchService(_ finding: AuditFinding, at source: URL) -> Bool {
        guard finding.kind == .launchAgent || finding.kind == .launchDaemon,
              source.pathExtension == "plist",
              let values = try? source.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              values.isSymbolicLink != true, values.isRegularFile == true else { return false }
        return source.deletingLastPathComponent().path == "/Library/LaunchAgents" || source.deletingLastPathComponent().path == "/Library/LaunchDaemons"
    }

    private nonisolated static func performScan() -> (apps: [URL], findings: [AuditFinding], agentCount: Int, daemonCount: Int, backgroundCount: Int) {
        let fm = FileManager.default
        let appDirs = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                       URL(fileURLWithPath: "/System/Applications/Utilities"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var appMap: [String: URL] = [:]
        for dir in appDirs { discoverApps(in: dir, into: &appMap) }
        let apps = Array(appMap.values)
        var idToApp: [String: URL] = [:]
        var appNameToApp: [String: URL] = [:]
        var publisherToApps: [String: [URL]] = [:]
        var teamToApps: [String: [URL]] = [:]
        var execToApp: [String: URL] = [:]
        var findings: [AuditFinding] = []
        for app in apps {
            let bundle = Bundle(url: app)
            let bid = bundle?.bundleIdentifier ?? "Unknown identifier"
            let exec = bundle?.executableURL
            let exists = exec.map { fm.isExecutableFile(atPath: $0.path) } ?? false
            if !bid.hasPrefix("Unknown") { idToApp[bid] = app }
            for appName in [bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String, app.deletingPathExtension().lastPathComponent].compactMap({ $0 }) { appNameToApp[appName.lowercased()] = app }
            let signature = signingSummary(app)
            if let publisher = developerName(from: signature) { publisherToApps[normalizedName(publisher), default: []].append(app) }
            if let team = teamIdentifier(from: signature) { teamToApps[team, default: []].append(app) }
            if let exec { execToApp[exec.standardizedFileURL.path] = app }
            let protected = app.path.hasPrefix("/System/") || app.path.hasPrefix("/usr/")
            findings.append(AuditFinding(name: app.deletingPathExtension().lastPathComponent, identifier: bid, path: app.path,
                parentApplication: nil, executableExists: exists, signingInfo: signingSummary(app),
                evidence: ["Application bundle discovered by filesystem inventory"] + (exists ? [] : ["Bundle executable is missing or not executable"]),
                riskScore: exists ? 0 : 85, recommendedAction: exists ? "No action" : "Review bundle integrity", status: protected ? .protected : (exists ? .healthy : .reviewRequired), kind: .application, protectedComponent: protected))
        }
        var agentCount = 0, daemonCount = 0
        let roots: [(URL, ComponentKind)] = [
            (fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"), .launchAgent),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), .launchAgent),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), .launchDaemon),
            (URL(fileURLWithPath: "/System/Library/LaunchAgents"), .launchAgent),
            (URL(fileURLWithPath: "/System/Library/LaunchDaemons"), .launchDaemon)
        ]
        var seen: [String: Int] = [:]
        var formerAppRoots: [String: (service: String, path: String)] = [:]
        for (root, kind) in roots {
            guard let files = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            for file in files where file.pathExtension == "plist" {
                if kind == .launchDaemon { daemonCount += 1 } else { agentCount += 1 }
                let sys = file.path.hasPrefix("/System/")
                let parsed = (try? Data(contentsOf: file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) as? [String: Any] }
                let label = parsed?["Label"] as? String ?? file.deletingPathExtension().lastPathComponent
                let program = parsed?["Program"] as? String ?? ((parsed?["ProgramArguments"] as? [String])?.first ?? "")
                let owner = idToApp[label].map { $0.path } ?? associatedAppPath(for: label, ids: idToApp) ?? idToApp[label.components(separatedBy: ".").dropLast().joined(separator: ".")].map { $0.path }
                let associated = owner ?? execToApp[program]?.path
                let exists = !program.isEmpty && fm.isExecutableFile(atPath: program)
                let malformed = parsed == nil
                let missingLabel = (parsed?["Label"] as? String) == nil
                let duplicate = seen[label, default: 0] > 0; seen[label, default: 0] += 1
                let protected = sys || label.hasPrefix("com.apple.") || program.hasPrefix("/System/")
                let appHint = inferredAppHint(label)
                let orphanHelper = !malformed && !missingLabel && associated == nil && appHint.map { exists && pathIsAppSupport(program) && program.localizedCaseInsensitiveContains($0) } == true
                if orphanHelper, let appHint {
                    formerAppRoots[appHint] = (label, program)
                    let helperURL = URL(fileURLWithPath: program).standardizedFileURL
                    let home = fm.homeDirectoryForCurrentUser.standardizedFileURL
                    if helperURL.path.hasPrefix(home.path + "/"), !findings.contains(where: { $0.path == helperURL.path }) {
                        findings.append(AuditFinding(name: helperURL.lastPathComponent, identifier: label, path: helperURL.path,
                            parentApplication: "Former app: \(appHint)", executableExists: true, signingInfo: signingSummary(helperURL),
                            evidence: ["Executable path and service identifier point to former app \(appHint)", "Referenced by background registration \(label)"],
                            riskScore: 82, recommendedAction: "Review, then permanently delete this former app helper", status: .orphanCandidate, kind: .helper))
                    }
                }
                var evidence: [String] = []
                if malformed { evidence.append("Invalid or unreadable property list") }
                if missingLabel { evidence.append("Property list is missing the required LaunchAgent Label") }
                if program.isEmpty { evidence.append("No executable path declared") }
                else if !exists { evidence.append("Declared executable is missing or not executable") }
                if associated == nil {
                    evidence.append("No installed application matched the identifier or executable")
                    if let appHint { evidence.append("Possible app family: \(appHint) software (identifier-based guess; not confirmed)") }
                }
                if orphanHelper, let appHint { evidence.append("Helper path and service identifier point to former app \(appHint)") }
                if duplicate { evidence.append("Duplicate service label discovered") }
                let risk = protected ? 0 : (orphanHelper ? 82 : (malformed || missingLabel ? 75 : (!exists && !program.isEmpty ? 68 : (associated == nil ? 48 : (duplicate ? 45 : 0)))))
                let staleService = !program.isEmpty && !exists && associated == nil && !malformed && !missingLabel
                let status: FindingStatus = protected ? .protected : (risk == 0 ? .healthy : ((orphanHelper || staleService) ? .orphanCandidate : .reviewRequired))
                findings.append(AuditFinding(name: label, identifier: label, path: file.path, parentApplication: associated,
                    executableExists: program.isEmpty ? nil : exists, signingInfo: program.isEmpty ? "Not available" : signingSummary(URL(fileURLWithPath: program)),
                    evidence: evidence.isEmpty ? ["Property list is valid; executable path resolves"] : evidence,
                riskScore: risk, recommendedAction: risk == 0 ? "No action" : ((orphanHelper || staleService) ? "Review and permanently delete this stale service" : "Review registration and owning application"), status: status, kind: kind, protectedComponent: protected))
            }
        }
        let supportRoots = [fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")]
        for (hint, source) in formerAppRoots {
            for supportRoot in supportRoots {
                guard let children = try? fm.contentsOfDirectory(at: supportRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
                for child in children {
                    let values = try? child.resourceValues(forKeys: [.isDirectoryKey])
                    guard values?.isDirectory == true, (Self.normalizedName(child.lastPathComponent) == Self.normalizedName(hint) || Self.normalizedName(child.lastPathComponent).hasPrefix(Self.normalizedName(hint))) else { continue }
                    let path = child.standardizedFileURL.path
                    guard !findings.contains(where: { $0.path == path }) else { continue }
                    findings.append(AuditFinding(name: child.lastPathComponent, identifier: hint, path: path, parentApplication: "Former app: \(hint)", executableExists: nil, signingInfo: "Not applicable", evidence: ["Support folder matches the missing app's background helper", "No matching application bundle was discovered", "Related registration: \(source.service)"], riskScore: 82, recommendedAction: "Review contents, then permanently delete this folder", status: .orphanCandidate, kind: supportRoot.lastPathComponent == "Caches" ? .cache : .supportDirectory))
                }
            }
        }
        for (hint, _) in formerAppRoots {
            let marker = "Former app: \(hint)"
            for index in findings.indices where findings[index].identifier.localizedCaseInsensitiveContains(hint) && findings[index].parentApplication == nil && findings[index].status == .orphanCandidate {
                findings[index].parentApplication = marker
            }
        }
        let btm = runBTMDump()
        let btmCount = btm.entries.count
        for entry in btm.entries where entry.type != "developer" {
            let path = (entry.path.map(normalizeCurrentUserPath) ?? "")
            let identifiers = [entry.bundleID, entry.parentIdentifier, entry.identifier] .compactMap { $0 } + entry.embeddedItemIdentifiers
            let ownerByIdentifier = identifiers.compactMap { value -> String? in
                guard let bundleID = bundleIdentifier(fromBTMIdentifier: value) else { return nil }
                return idToApp[bundleID]?.path ?? associatedAppPath(for: bundleID, ids: idToApp)
            }.first
            let ownerByTeam = entry.teamIdentifier.flatMap { appForTeam($0, teams: teamToApps, bundleIDs: identifiers, ids: idToApp) }?.path
            let owner = ownerByIdentifier ?? ownerByTeam ?? appNameToApp[entry.name.lowercased()]?.path ?? appForPublisher(entry.developerName ?? entry.name, publishers: publisherToApps)?.path ?? (path.isEmpty ? nil : (execToApp[path]?.path ?? idToApp.values.first(where: { path.hasPrefix($0.path + "/") } )?.path))
            let exists = path.isEmpty ? nil : fm.fileExists(atPath: path)
            let score = owner == nil && exists == false ? 68 : (owner == nil ? 25 : 0)
            let identityEvidence = [entry.bundleID.map { "Bundle identifier: \($0)" }, entry.identifier.map { "BTM identifier: \($0)" }, entry.parentIdentifier.map { "Parent identifier: \($0)" }, entry.teamIdentifier.map { "Team identifier: \($0)" }, entry.developerName.map { "Developer: \($0)" }].compactMap { $0 } + entry.embeddedItemIdentifiers.map { "Embedded item: \($0)" }
            findings.append(AuditFinding(name: entry.name, identifier: entry.bundleID ?? entry.name, path: path.isEmpty ? "BTM diagnostic record" : path,
                parentApplication: owner, executableExists: exists, signingInfo: path.isEmpty ? "Not available" : signingSummary(URL(fileURLWithPath: path)),
                evidence: ["Discovered by sfltool dumpbtm (best-effort text parser)"] + identityEvidence + (ownerByIdentifier != nil ? ["Parent app matched from the BTM bundle or parent identifier"] : []) + (ownerByTeam != nil ? ["Parent app matched by signed team identifier"] : []) + (owner == nil ? ["No installed application matched this registration"] : []) + (exists == false ? ["Referenced path is missing"] : []),
                riskScore: score, recommendedAction: score > 0 ? "Review in System Settings; do not modify the BTM database" : "No action",
                status: score >= 65 ? .orphanCandidate : (score > 0 ? .reviewRequired : .healthy), kind: .backgroundRegistration))
        }
        return (apps, findings, agentCount, daemonCount, btmCount)
    }

    private nonisolated static func inferredAppHint(_ identifier: String) -> String? {
        let parts = identifier.split(separator: ".").map(String.init)
        guard parts.count >= 3 else { return nil }
        let reserved = Set(["com", "org", "net", "us", "co", "io", "app", "edu", "gov"] )
        let candidate = reserved.contains(parts[0].lowercased()) ? parts[1] : parts[0]
        let cleaned = candidate.filter { $0.isLetter || $0.isNumber }
        return cleaned.count >= 4 ? cleaned.capitalized : nil
    }
    private nonisolated static func normalizedName(_ value: String) -> String { String(value.lowercased().filter { $0.isLetter || $0.isNumber }) }
    private nonisolated static func pathIsAppSupport(_ path: String) -> Bool { path.contains("/Library/Application Support/") || path.contains("/Library/Caches/") }
    private nonisolated static func normalizeCurrentUserPath(_ path: String) -> String {
        let prefix = "/Users/\(getuid())/"
        guard path.hasPrefix(prefix) else { return path }
        let relative = String(path.dropFirst(prefix.count))
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relative).standardizedFileURL.path
    }
    private nonisolated static func associatedAppPath(for label: String, ids: [String: URL]) -> String? {
        let lowerLabel = label.lowercased()
        let helperSuffixes = ["helper", "clean", "updater", "agent", "daemon", "service", "loginitem", "launcher", "standalone", "background", "autoupdate"]
        for (bundleID, appURL) in ids {
            let bid = bundleID.lowercased()
            guard lowerLabel.hasPrefix(bid) else { continue }
            let suffix = String(lowerLabel.dropFirst(bid.count))
            if suffix.isEmpty || helperSuffixes.contains(where: { suffix.hasPrefix($0) }) { return appURL.path }
            // BTM plug-ins and extensions use arbitrary bundle-ID suffixes, for example
            // com.example.app.dock-tile-plugin. Keep matching on a full dotted component.
            if suffix.hasPrefix("."), suffix.dropFirst().first?.isLetter == true { return appURL.path }
        }
        return nil
    }
    private nonisolated static func bundleIdentifier(fromBTMIdentifier value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return nil }
        // BTM prefixes identifiers with an item type number, e.g. 2.com.vendor.app.
        if Int(parts[0]) != nil { return parts.dropFirst().joined(separator: ".") }
        return trimmed
    }
    private nonisolated static func teamIdentifier(from signing: String) -> String? {
        guard let marker = signing.range(of: "Team ID: ") else { return nil }
        return signing[marker.upperBound...].components(separatedBy: " · ").first
    }
    private nonisolated static func appForTeam(_ team: String, teams: [String: [URL]], bundleIDs: [String], ids: [String: URL]) -> URL? {
        let matches = Dictionary(grouping: teams[team] ?? [], by: \.standardizedFileURL.path).compactMap { $0.value.first }
        guard !matches.isEmpty else { return nil }
        if let exactIdentifier = bundleIDs.compactMap(bundleIdentifier(fromBTMIdentifier:)).first(where: { ids[$0] != nil }), let exact = ids[exactIdentifier], matches.contains(where: { $0.path == exact.path }) { return exact }
        if matches.count == 1 { return matches[0] }
        return nil
    }
    private nonisolated static func discoverApps(in dir: URL, into map: inout [String: URL]) {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        for case let url as URL in e where url.pathExtension == "app" { map[url.standardizedFileURL.path] = url; e.skipDescendants() }
    }
    private nonisolated static func signingSummary(_ url: URL) -> String {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code else { return "Unsigned or unavailable" }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return "Signature unavailable" }
        let identifier = dict[kSecCodeInfoIdentifier as String] as? String ?? "Identifier unavailable"
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        let certs = dict[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        let publisher = certs.compactMap { SecCertificateCopySubjectSummary($0) as String? }.compactMap { subject -> String? in
            guard let colon = subject.firstIndex(of: ":") else { return nil }
            let value = subject[subject.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard value.localizedCaseInsensitiveContains("Application") else { return nil }
            return value.components(separatedBy: " (").first?.trimmingCharacters(in: .whitespaces)
        }.first
        return ["Identifier: \(identifier)", publisher.map { "Developer: \($0)" }, team.map { "Team ID: \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
    private nonisolated static func developerName(from signing: String) -> String? {
        guard let marker = signing.range(of: "Developer: ") else { return nil }
        return signing[marker.upperBound...].components(separatedBy: " · ").first
    }
    private nonisolated static func appForPublisher(_ publisher: String, publishers: [String: [URL]]) -> URL? {
        let matches = Dictionary(grouping: publishers[normalizedName(publisher)] ?? [], by: \.standardizedFileURL.path).compactMap { $0.value.first }
        guard !matches.isEmpty else { return nil }
        let publisherBrand = brandKey(publisher)
        let exactProductMatches = matches.filter { appURL in
            let bundle = Bundle(url: appURL)
            let names = [bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String, appURL.deletingPathExtension().lastPathComponent].compactMap { $0 }
            return names.contains { brandKey($0) == publisherBrand }
        }
        if exactProductMatches.count == 1 { return exactProductMatches[0] }
        return matches.count == 1 ? matches[0] : nil
    }
    private nonisolated static func brandKey(_ value: String) -> String {
        let suffixes = Set(["inc", "llc", "ltd", "limited", "sa", "sarl", "gmbh", "corp", "corporation", "company", "co", "opco", "developer", "id", "application"])
        return value.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !suffixes.contains($0) }.joined()
    }
    private nonisolated static func runBTMDump() -> (entries: [BTMEntry], message: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sfltool"); p.arguments = ["dumpbtm"]
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        do { try p.run(); DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8) { if p.isRunning { p.terminate() } }; p.waitUntilExit(); let data = out.fileHandleForReading.readDataToEndOfFile(); guard let text = String(data: data, encoding: .utf8) else { return ([], "") }
            // Parse only recognized field names. In particular, `Developer Name` is
            // metadata, not the start of another record. BTM remains diagnostic only.
            var rows: [BTMEntry] = []
            var current: BTMEntry?
            var collectingEmbeddedIDs = false
            func flush() { if let current, !current.name.isEmpty, current.type != "developer" { rows.append(current) }; current = nil; collectingEmbeddedIDs = false }
            func field(_ line: String) -> (String, String)? {
                guard let colon = line.firstIndex(of: ":") else { return nil }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                return (key, value)
            }
            for line in text.components(separatedBy: .newlines) {
                let l = line.trimmingCharacters(in: .whitespaces)
                if l.isEmpty { continue }
                if l.hasPrefix("#"), l.hasSuffix(":") { flush(); current = BTMEntry(name: "", bundleID: nil, identifier: nil, parentIdentifier: nil, teamIdentifier: nil, developerName: nil, type: nil, path: nil, embeddedItemIdentifiers: []); continue }
                guard current != nil else { continue }
                if collectingEmbeddedIDs, l.hasPrefix("#"), let colon = l.firstIndex(of: ":") {
                    let identifier = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !identifier.isEmpty { current?.embeddedItemIdentifiers.append(identifier) }
                    continue
                }
                guard let (key, value) = field(l) else { continue }
                switch key {
                case "name": current?.name = value
                case "bundle identifier", "bundleid": current?.bundleID = value == "(null)" ? nil : value
                case "identifier": current?.identifier = value == "(null)" ? nil : value
                case "parent identifier": current?.parentIdentifier = value == "(null)" ? nil : value
                case "team identifier": current?.teamIdentifier = value == "(null)" ? nil : value
                case "developer name": current?.developerName = value == "(null)" ? nil : value
                case "type": current?.type = value.components(separatedBy: " (").first?.lowercased()
                case "url", "executable path": if value.hasPrefix("/") { current?.path = value }
                case "embedded item identifiers": collectingEmbeddedIDs = true
                default: break
                }
            }; flush(); return (rows, "")
        } catch { return ([], "sfltool unavailable: \(error.localizedDescription)") }
    }

    func deletePermanently(_ finding: AuditFinding) throws {
        guard canDeletePermanently(finding) else { throw AuditError.unsafePath }
        let source = URL(fileURLWithPath: finding.path).standardizedFileURL
        if isSystemLaunchService(finding, at: source) {
            try deleteSystemLaunchServicesWithAdministratorAuthorization([finding])
            return
        }
        if finding.kind == .launchAgent { try stopLaunchAgentIfRunning(finding, at: source) }
        try fm.removeItem(at: source)
        cleanupHistory.insert(CleanupRecord(name: finding.name, originalPath: source.path, deletedAt: Date()), at: 0)
        cleanupHistory = Array(cleanupHistory.prefix(200))
        saveState()
    }

    func deleteGroup(_ findings: [AuditFinding]) throws {
        guard !findings.isEmpty, findings.allSatisfy(canDeletePermanently) else { throw AuditError.unsafePath }
        let ordered = findings.sorted { ($0.kind == .launchAgent) && ($1.kind != .launchAgent) }
        let systemServices = ordered.filter { isSystemLaunchService($0, at: URL(fileURLWithPath: $0.path).standardizedFileURL) }
        if !systemServices.isEmpty { try deleteSystemLaunchServicesWithAdministratorAuthorization(systemServices) }
        for finding in ordered where !systemServices.contains(where: { $0.id == finding.id }) { try deletePermanently(finding) }
    }

    private func stopLaunchAgentIfRunning(_ finding: AuditFinding, at source: URL) throws {
        guard source.path.hasPrefix(fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents").path + "/") else { return }
        let domain = "gui/\(getuid())"
        let service = "\(domain)/\(finding.identifier)"
        guard let currentStatus = launchctlStatus(["print", service]) else { throw AuditError.couldNotStopService }
        guard currentStatus == 0 else { return }
        guard launchctlStatus(["bootout", domain, source.path]) == 0 else { throw AuditError.couldNotStopService }
    }

    private func launchctlStatus(_ arguments: [String]) -> Int32? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run(); process.waitUntilExit(); return process.terminationStatus } catch { return nil }
    }

    private func deleteSystemLaunchServicesWithAdministratorAuthorization(_ findings: [AuditFinding]) throws {
        let commands = findings.map { finding -> String in
            let source = URL(fileURLWithPath: finding.path).standardizedFileURL
            let domain = finding.kind == .launchDaemon ? "system" : "gui/\(getuid())"
            let service = "\(domain)/\(finding.identifier)"
            let path = shellQuoted(source.path)
            let target = shellQuoted(service)
            let bootoutDomain = shellQuoted(domain)
            return "if /bin/launchctl print \(target) >/dev/null 2>&1; then /bin/launchctl bootout \(bootoutDomain) \(path); fi && /bin/rm -f -- \(path)"
        }
        let command = commands.joined(separator: " && ")
        let script = "do shell script \(appleScriptQuoted(command)) with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let removed = findings.filter { !fm.fileExists(atPath: $0.path) }
            for finding in removed { cleanupHistory.insert(CleanupRecord(name: finding.name, originalPath: finding.path, deletedAt: Date()), at: 0) }
            if !removed.isEmpty { cleanupHistory = Array(cleanupHistory.prefix(200)); saveState() }
            guard process.terminationStatus == 0, removed.count == findings.count else { throw AuditError.adminCleanupFailed }
        } catch let error as AuditError {
            throw error
        } catch {
            throw AuditError.adminCleanupFailed
        }
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptQuoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\""
    }

    func restore(_ record: QuarantineRecord) throws {
        let source = URL(fileURLWithPath: record.storedPath).standardizedFileURL
        let dest = URL(fileURLWithPath: record.originalPath).standardizedFileURL
        guard source.path.hasPrefix(quarantineRoot.path + "/"), !fm.fileExists(atPath: dest.path), dest.path.hasPrefix("/Users/") else { throw AuditError.restoreConflict }
        let digest = try checksum(at: source)
        guard digest == record.sha256 else { throw AuditError.checksum }
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: source, to: dest)
        try fm.setAttributes([.posixPermissions: NSNumber(value: record.permissions)], ofItemAtPath: dest.path)
        quarantined.removeAll { $0.id == record.id }; saveState()
    }

    private func checksum(at url: URL) throws -> String {
        var hasher = SHA256()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { throw AuditError.unsafePath }
        if isDir.boolValue {
            let urls = (fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? []).sorted { $0.path < $1.path }
            for item in urls {
                let values = try item.resourceValues(forKeys: [.isRegularFileKey])
                guard values.isRegularFile == true else { continue }
                hasher.update(data: Data(item.path.dropFirst(url.path.count).utf8))
                let handle = try FileHandle(forReadingFrom: item); defer { try? handle.close() }
                while true { let chunk = try handle.read(upToCount: 1_048_576) ?? Data(); if chunk.isEmpty { break }; hasher.update(data: chunk) }
            }
        } else {
            let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
            while true { let chunk = try handle.read(upToCount: 1_048_576) ?? Data(); if chunk.isEmpty { break }; hasher.update(data: chunk) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func exportReports() throws -> (URL, URL) {
        try fm.createDirectory(at: supportRoot, withIntermediateDirectories: true)
        let report = AuditReport(generatedAt: Date(), system: ProcessInfo.processInfo.operatingSystemVersionString, findings: findings, quarantine: quarantined, scanDate: lastScan)
        let json = supportRoot.appendingPathComponent("Shypyrgy-Audit-\(Int(Date().timeIntervalSince1970)).json")
        try JSONEncoder.pretty.encode(report).write(to: json)
        let html = supportRoot.appendingPathComponent(json.deletingPathExtension().lastPathComponent + ".html")
        try report.html.write(to: html, atomically: true, encoding: .utf8)
        return (json, html)
    }
    private func loadState() {
        if let d = try? Data(contentsOf: manifestURL), let q = try? JSONDecoder.iso.decode([QuarantineRecord].self, from: d) { quarantined = q }
        if let d = try? Data(contentsOf: cleanupHistoryURL), let h = try? JSONDecoder.iso.decode([CleanupRecord].self, from: d) { cleanupHistory = h }
        if let d = try? Data(contentsOf: snapshotsURL), let h = try? JSONDecoder.iso.decode([ScanSnapshot].self, from: d) {
            if h.first?.schemaVersion == 2 {
                scanHistory = h; lastScan = h.first?.date; findings = h.first?.findings ?? []
                applications = findings.filter { $0.kind == .application }.map { URL(fileURLWithPath: $0.path) }
            } else {
                // Classification rules changed: discard old findings so earlier false positives are not shown as current.
                scanHistory = []; lastScan = nil; findings = []; applications = []; saveState()
            }
        }
    }
    private func saveState() {
        try? fm.createDirectory(at: supportRoot, withIntermediateDirectories: true)
        try? JSONEncoder.pretty.encode(quarantined).write(to: manifestURL, options: .atomic)
        try? JSONEncoder.pretty.encode(cleanupHistory).write(to: cleanupHistoryURL, options: .atomic)
        try? JSONEncoder.pretty.encode(scanHistory).write(to: snapshotsURL, options: .atomic)
    }
}

enum AuditError: LocalizedError {
    case protected, unsafePath, restoreConflict, checksum, couldNotStopService, adminCleanupFailed
    var errorDescription: String? { switch self { case .protected: "Protected system components cannot be cleaned up."; case .unsafePath: "This item is not a removable file in your home folder or a supported launch service."; case .restoreConflict: "The original path exists, or the item is outside Shypyrgy quarantine."; case .checksum: "Checksum verification failed; restoration was stopped."; case .couldNotStopService: "The background service could not be stopped, so its files were left in place."; case .adminCleanupFailed: "Administrator authorization was canceled or the launch service could not be removed. Its file was left in place." } }
}

struct AuditReport: Codable {
    let generatedAt: Date; let system: String; let findings: [AuditFinding]; let quarantine: [QuarantineRecord]; let scanDate: Date?
    var html: String {
        let rows = findings.map { f in "<tr><td>\(esc(f.name))</td><td>\(esc(f.status.rawValue))</td><td>\(f.riskScore)</td><td><code>\(esc(f.path))</code></td><td>\(esc(f.evidence.joined(separator: "; ")))</td></tr>" }.joined()
        return "<!doctype html><meta charset='utf-8'><title>Shypyrgy Audit</title><style>body{font:14px -apple-system;margin:40px;color:#222}table{border-collapse:collapse;width:100%}td,th{padding:9px;border-bottom:1px solid #ddd;text-align:left}code{overflow-wrap:anywhere}</style><h1>Shypyrgy Audit</h1><p>Generated \(esc(generatedAt.formatted())) · \(esc(system)) · \(findings.count) findings</p><table><thead><tr><th>Name</th><th>Status</th><th>Risk</th><th>Path</th><th>Evidence</th></tr></thead><tbody>\(rows)</tbody></table>"
    }
    private func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
}
private extension JSONDecoder { static var iso: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }
private extension JSONEncoder { static var pretty: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e } }
