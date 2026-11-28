import Foundation

enum ScanSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", scanner = "System Scanner", services = "Background Services"
    case applications = "Applications", findings = "Findings", cleanup = "Cleanup Center"
    case quarantine = "Quarantine", restore = "Restore Center", reports = "Reports", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2"; case .scanner: "waveform.path.ecg"; case .services: "gearshape.2"
        case .applications: "app.dashed"; case .findings: "exclamationmark.triangle"; case .cleanup: "sparkles"
        case .quarantine: "archivebox"; case .restore: "arrow.uturn.backward.circle"; case .reports: "doc.text"
        case .settings: "gearshape"
        }
    }
}

enum FindingStatus: String, Codable { case healthy, reviewRequired = "Needs review", orphanCandidate = "Likely leftover", protected }
enum ComponentKind: String, Codable { case application, launchAgent, launchDaemon, backgroundRegistration, supportDirectory, cache, helper }

struct AuditFinding: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var identifier: String
    var path: String
    var parentApplication: String?
    var executableExists: Bool?
    var signingInfo: String
    var evidence: [String]
    var riskScore: Int
    var recommendedAction: String
    var status: FindingStatus
    var kind: ComponentKind
    var protectedComponent: Bool = false
}

struct QuarantineRecord: Identifiable, Codable {
    var id: UUID = UUID()
    var originalPath: String
    var storedPath: String
    var originalOwner: String
    var permissions: Int
    var sha256: String
    var timestamp: Date
    var findingID: UUID
    var reason: String
}

struct CleanupRecord: Identifiable, Codable {
    var id: UUID = UUID()
    var name: String
    var originalPath: String
    var deletedAt: Date
}

struct ScanSnapshot: Codable {
    var schemaVersion: Int? = nil
    var date: Date
    var findings: [AuditFinding]
    var applicationCount: Int
    var agentCount: Int
    var daemonCount: Int
    var backgroundCount: Int
}
