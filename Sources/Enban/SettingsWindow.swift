import AppKit
import UniformTypeIdentifiers

/// 设置窗口。两项：跳不跳片头，受保护的碟用哪个后端放（`Backend`）。
///
/// 单页窗口的规矩照 Apple HIG「Settings」；「列出认得的，末尾放其他…，取消就退回原来的」照 Transmission 的下载位置；
/// 尺寸照 NetNewsWire 的 GeneralPreferencesView.xib 量的：标签靠右、离控件 8，控件宽 279，四周 20。
final class SettingsWindow: NSWindow, NSWindowDelegate {
    private static let width = 279.0

    private let skip = NSButton(checkboxWithTitle: tr("Skip warnings and logos"), target: nil, action: nil)
    private let popup = NSPopUpButton()
    private let note = NSTextField(wrappingLabelWithString: "")
    private let makeMKV = NSButton(title: "", target: nil, action: nil)
    private let files = Dictionary(uniqueKeysWithValues: ProtectionKind.allCases.map { ($0, NSTextField(labelWithString: "")) })
    private var fileRows: [NSGridRow] = []
    private var makeMKVRow: NSGridRow?

    init() {
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        title = tr("Enban Settings")
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]   // 主窗口全屏时也开在同一个画面上
        delegate = self

        skip.target = self
        skip.action = #selector(toggleSkip)
        popup.target = self
        popup.action = #selector(selectBackend)
        popup.setAccessibilityLabel(tr("Protection backend:"))
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = Self.width
        makeMKV.target = self
        makeMKV.action = #selector(openMakeMKV)

        let grid = NSGridView(numberOfColumns: 2, rows: 0)
        grid.columnSpacing = 8
        grid.rowSpacing = 8
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.addRow(with: [NSTextField(labelWithString: tr("Opening:")), skip]).bottomPadding = 12
        grid.addRow(with: [NSTextField(labelWithString: tr("Protection backend:")), popup])
        for (tag, kind) in ProtectionKind.allCases.enumerated() {
            let file = files[kind]!
            file.lineBreakMode = .byTruncatingMiddle
            file.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            file.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let choose = NSButton(title: tr("Choose…"), target: self, action: #selector(chooseFile))
            choose.tag = tag
            let row = NSStackView(views: [file, choose])
            row.alignment = .firstBaseline
            row.distribution = .fill
            row.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
            fileRows.append(grid.addRow(with: [NSTextField(labelWithString: kind.label), row]))
        }
        grid.addRow(with: [NSGridCell.emptyContentView, note])
        makeMKVRow = grid.addRow(with: [NSGridCell.emptyContentView, makeMKV])
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            popup.widthAnchor.constraint(equalToConstant: Self.width),
            note.widthAnchor.constraint(equalToConstant: Self.width),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
        contentView = content
        reload()
        center()
    }

    /// 去装了 MakeMKV 再回来，也要认得出。
    func windowDidBecomeKey(_ notification: Notification) { reload() }

    private func reload() {
        skip.state = UserDefaults.standard.bool(forKey: "skipOpening") ? .on : .off
        let paths = Backend.paths(), current = Backend(paths: paths), providers = NativeProviders(paths: paths)
        popup.removeAllItems()
        for backend in Backend.allCases where backend != .libaacs || backend.isInstalled || backend == current {
            if backend == .other { popup.menu?.addItem(.separator()) }
            let item = NSMenuItem(title: backend.title(isCurrent: backend == current), action: nil, keyEquivalent: "")
            item.representedObject = backend
            popup.menu?.addItem(item)
            if backend == current { popup.select(item) }
        }
        for (kind, file) in files {
            let path = paths[kind] ?? ""
            let name = path.isEmpty ? tr("Not Set") : (path as NSString).lastPathComponent
            file.stringValue = providers.fileFailure(of: kind).map { "\(name) — \($0.label)" } ?? name
            file.toolTip = path
        }
        fileRows.forEach { $0.isHidden = current != .other }
        makeMKVRow?.isHidden = current != .makeMKV
        makeMKV.title = current.isInstalled ? tr("Open MakeMKV") : tr("Download MakeMKV")
        note.stringValue = current.note + "\n" + tr("Only for encrypted discs. Applies the next time you open a disc.")

        contentView?.layoutSubtreeIfNeeded()
        let top = frame.maxY
        setContentSize(contentView?.fittingSize ?? .zero)
        setFrameTopLeftPoint(NSPoint(x: frame.minX, y: top))   // 变高变矮时标题栏不动
    }

    @objc private func toggleSkip() {
        UserDefaults.standard.set(skip.state == .on, forKey: "skipOpening")
        Trace.write("skipOpening \(skip.state == .on)")
    }

    @objc private func selectBackend() {
        guard let backend = popup.selectedItem?.representedObject as? Backend, backend != Backend(paths: Backend.paths()) else { return }
        if backend == .other { choose(.aacs, keeping: [:]) } else { save(backend.paths) }
    }

    @objc private func chooseFile(_ sender: NSButton) { choose(ProtectionKind.allCases[sender.tag], keeping: Backend.paths()) }

    private func choose(_ kind: ProtectionKind, keeping paths: [ProtectionKind: String]) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dylib")].compactMap { $0 }
        panel.treatsFilePackagesAsDirectories = true   // 库多半在别的 app 里面
        panel.resolvesAliases = false                  // Homebrew 的链接指到带版本号的目录，升级后就没了
        panel.message = tr("Choose a library with the same interface as %@.", kind.interface)
        if let path = paths[kind], !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent() }
        panel.beginSheetModal(for: self) { [weak self] response in
            guard response == .OK, let url = panel.url else { self?.reload(); return }
            self?.save(paths.merging([kind: url.path]) { $1 })
        }
    }

    private func save(_ paths: [ProtectionKind: String]) {
        Backend.save(paths)
        Trace.write("backend \(Backend(paths: paths))")
        reload()
    }

    @objc private func openMakeMKV() {
        NSWorkspace.shared.open(Backend.makeMKV.isInstalled ? URL(fileURLWithPath: Backend.makeMKVApp) : URL(string: "https://www.makemkv.com/download/")!)
    }
}

private extension Backend {
    func title(isCurrent: Bool) -> String {
        switch self {
        case .makeMKV: "MakeMKV"
        case .libaacs: "libaacs (Homebrew)"
        case .other: isCurrent ? tr("Other Library") : tr("Other Library…")
        case .none: tr("Do Not Use")
        }
    }

    var note: String {
        switch self {
        case .makeMKV:
            guard isInstalled else { return tr("MakeMKV is not in the Applications folder.") }
            let info = NSDictionary(contentsOfFile: Self.makeMKVApp + "/Contents/Info.plist")
            let version = (info?["CFBundleShortVersionString"] as? String ?? "").trimmingCharacters(in: ["v"])
            return tr("MakeMKV %@. Register it or start its trial in MakeMKV first.", version)
        case .libaacs: return tr("You need to supply the keys yourself. Some drives reject its certificate.")
        case .other: return tr("BD+ discs need both.")
        case .none: return tr("Encrypted discs cannot be played.")
        }
    }
}

private extension ProtectionKind {
    var label: String { self == .aacs ? "AACS:" : "BD+:" }
    var interface: String { self == .aacs ? "libaacs" : "libbdplus" }
}

private extension ProviderFailure {
    var label: String {
        switch self {
        case .pathNotFound: tr("File Missing")
        case .wrongArchitecture: tr("Wrong Architecture")
        default: tr("Not a Dynamic Library")
        }
    }
}
