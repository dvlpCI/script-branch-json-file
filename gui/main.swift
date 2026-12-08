import SwiftUI
import UniformTypeIdentifiers

// MARK: - JSON Models
struct MenuItemData: Decodable, Identifiable {
    let name: String
    let des: String
    let action: String
    let actionType: ActionType
    let execMode: String?
    var id: String { name }

    enum ActionType { case command, execSourceFunAndArgs }

    enum CodingKeys: String, CodingKey {
        case name = "key"
        case des
        case command
        case execSourceFunAndArgs
        case execMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        des = try c.decode(String.self, forKey: .des)
        execMode = try c.decodeIfPresent(String.self, forKey: .execMode)
        if let val = try? c.decode(String.self, forKey: .execSourceFunAndArgs) {
            action = val
            actionType = .execSourceFunAndArgs
        } else {
            action = try c.decode(String.self, forKey: .command)
            actionType = .command
        }
    }
}

struct CategoryData: Decodable, Identifiable {
    let categoryId: String
    let categoryValues: [MenuItemData]
    var id: String { categoryId }
    enum CodingKeys: String, CodingKey {
        case categoryId = "type", categoryValues = "values"
    }
}

struct MenuSource: Identifiable {
    let id: String
    let displayName: String
    let jsonPath: String
    let categoryType: String
    var categories: [CategoryData]
    let isUserAdded: Bool
}

struct MenuJSON: Decodable {
    struct DynamicCodingKeys: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    let categories: [CategoryData]

    static func decode(from data: Data, type: String?) throws -> MenuJSON {
        let decoder = JSONDecoder()
        let container = try decoder.decode(MenuJSONDecoderContainer.self, from: data)
        let keysToTry: [String]
        if let type = type { keysToTry = [type] }
        else { keysToTry = ["catalog", "custom"] }

        for key in keysToTry {
            if let k = DynamicCodingKeys(stringValue: key),
               let cats = container.dict[k.stringValue] {
                return MenuJSON(categories: cats)
            }
        }
        throw DecodingError.dataCorrupted(.init(
            codingPath: [], debugDescription: "未找到有效的分类 key（尝试: \(keysToTry.joined(separator: ", "))）"
        ))
    }
}

struct MenuJSONDecoderContainer: Decodable {
    let dict: [String: [CategoryData]]
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        dict = try c.decode([String: [CategoryData]].self)
    }
}

// MARK: - App
@main
struct QtoolApp: App {
    var body: some Scene {
        WindowGroup { ContentView().frame(minWidth: 500, minHeight: 400) }
    }
}

// MARK: - Content View


struct ContentView: View {
    @State private var menuSources: [MenuSource] = []
    @State private var selectedSourceId: String = ""
    @State private var basePath: String = ""
    @State private var binDir: String = ""
    @State private var errorMessage: String? = nil
    @State private var searchText: String = ""
    @State private var selectedCategory: String? = nil
    @State private var executedAction: String? = nil
    @State private var showSettings = false

    var currentSource: MenuSource? {
        menuSources.first { $0.id == selectedSourceId }
    }

    var currentCategories: [CategoryData] {
        currentSource?.categories ?? []
    }

    var filteredCategories: [CategoryData] {
        if !searchText.isEmpty {
            return currentCategories.compactMap { cat in
                let filtered = cat.categoryValues.filter {
                    $0.name.localizedCaseInsensitiveContains(searchText) ||
                    $0.des.localizedCaseInsensitiveContains(searchText)
                }
                return filtered.isEmpty ? nil : CategoryData(categoryId: cat.categoryId, categoryValues: filtered)
            }
        }
        return currentCategories
    }

    var totalCount: Int {
        currentCategories.reduce(0) { $0 + $1.categoryValues.count }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    Spacer()
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.plain)
                    .help("查看当前菜单源")
                }
                if menuSources.count > 1 {
                    Picker("菜单源", selection: $selectedSourceId) {
                        ForEach(menuSources) { s in
                            Text(s.displayName).tag(s.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索操作...", text: $searchText)
                    .textFieldStyle(.plain)
                if !basePath.isEmpty, let src = currentSource {
                    Button {
                        NSWorkspace.shared.open(URL(fileURLWithPath: src.jsonPath))
                    } label: {
                        Text(src.jsonPath)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.link)
                    .help("打开 JSON 文件")
                }
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor))

            if let err = errorMessage {
                ScrollView { Text(err).foregroundStyle(.red).padding() }
            } else {
                ZStack(alignment: .trailing) {
                    ScrollViewReader { proxy in
                        List {
                            ForEach(filteredCategories) { cat in
                                Section {
                                    ForEach(cat.categoryValues) { item in
                                        ActionRowView(
                                            item: item,
                                            isExecuted: executedAction == item.id,
                                            action: { execute(item) }
                                        )
                                    }
                                } header: {
                                    HStack(spacing: 4) {
                                        Text(cat.categoryId)
                                            .font(.caption)
                                            .foregroundStyle(selectedCategory == cat.categoryId ? Color.accentColor : .secondary)
                                            .fontWeight(selectedCategory == cat.categoryId ? .semibold : .regular)
                                        Text("(\(cat.categoryValues.count))")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .id(cat.id)
                            }
                        }
                        .listStyle(.sidebar)
                        .onChange(of: selectedCategory) { _, newValue in
                            if let id = newValue {
                                withAnimation { proxy.scrollTo(id, anchor: .top) }
                            }
                        }
                    }

                    CategoryIndexView(
                        categories: currentCategories,
                        selectedCategory: $selectedCategory
                    )
                }
            }

            if let src = currentSource {
                Divider()
                HStack(spacing: 4) {
                    Text("📄")
                        .font(.caption2)
                    Text(src.jsonPath)
                        .font(.caption2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("[\(src.categoryType)]")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Button("↻ 重载") {
                        restartApp()
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.blue)
                    .help("重新读取 JSON")
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(Color(nsColor: .controlBackgroundColor))
            }
        }
        .onAppear(perform: loadConfig)
        .sheet(isPresented: $showSettings) {
            MenuSourcesSettingsView(sources: menuSources, onRename: renameSource, onAdd: addSource, onDelete: deleteSource)
        }
    }

    func execute(_ item: MenuItemData) {
        withAnimation(.easeInOut(duration: 0.15)) {
            executedAction = item.id
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            executedAction = nil
        }
        if item.actionType == .command {
            // commandHasSourceEnvRef: 命令中引用了 $QBASE_CUSTOM_MENU 等 source 环境变量，
            // 但 zsh -l -c（非交互式 login shell）不会 source ~/.zshrc，变量不可用。
            // 临时方案：走 Terminal.app（交互式登录 shell）让变量正常解析。
            if shouldUseTerminal(item) {
                runInTerminal(item)
            } else if commandHasSourceEnvRef(item.action) {
                runInTerminal(item)
            } else {
                runCommand(item.action)
            }
        } else {
            runQtoolAction(item.action)
        }
    }

    func loadConfig() {
        let args = CommandLine.arguments
        let resourcesDir: String

        // Determine resourcesDir from binary location
        let arg0 = args[0]
        if arg0.hasPrefix("/") {
            binDir = (arg0 as NSString).deletingLastPathComponent
        } else {
            let cwd = FileManager.default.currentDirectoryPath
            let absPath = (cwd as NSString).appendingPathComponent(arg0)
            binDir = ((absPath as NSString).standardizingPath as NSString).deletingLastPathComponent
        }
        resourcesDir = (binDir as NSString).deletingLastPathComponent + "/Resources"

        // Collect source configs: CLI args or Info.plist
        struct SourceDef {
            let file: String; let type: String; let name: String; let isUserAdded: Bool
        }
        var sourceConfigs: [SourceDef] = []

        if args.count >= 3 && (args.count % 2 == 1) {
            // CLI: ./Qtool <path1> <type1> [<path2> <type2> ...]
            for i in stride(from: 1, to: args.count, by: 2) {
                let f = args[i]; let t = args[i+1]
                sourceConfigs.append(SourceDef(file: f, type: t, name: defaultMenuName(fromFile: f), isUserAdded: false))
            }
        } else if let sources = readBundleMenuSources() {
            for s in sources {
                if let file = s["file"], let type = s["type"] {
                    let name = s["name"] ?? defaultMenuName(fromFile: file)
                    sourceConfigs.append(SourceDef(file: file, type: type, name: name, isUserAdded: (s["origin"] ?? "") == "user"))
                }
            }
        }

        if sourceConfigs.isEmpty {
            // Fallback: search standard locations for qtool_menu_public.json
            var searchDirs: [String] = [binDir, (binDir as NSString).deletingLastPathComponent, resourcesDir]
            if let brewPath = brewQtoolLibPath() { searchDirs.append(brewPath) }
            for dir in searchDirs {
                let p = (dir as NSString).appendingPathComponent("qtool_menu_public.json")
                if FileManager.default.fileExists(atPath: p) {
                    sourceConfigs.append(SourceDef(file: "qtool_menu_public.json", type: "catalog", name: "qtool_menu_public", isUserAdded: false))
                    break
                }
            }
            if sourceConfigs.isEmpty {
                sourceConfigs.append(SourceDef(file: "qtool_menu_public.json", type: "catalog", name: "qtool_menu_public", isUserAdded: false))
            }
        }

        var loaded: [MenuSource] = []
        for def in sourceConfigs {
            let filePath: String
            if def.file.hasPrefix("/") {
                filePath = def.file
            } else {
                let searchDirs = [resourcesDir, binDir, (binDir as NSString).deletingLastPathComponent]
                var found = ""
                for d in searchDirs {
                    let p = (d as NSString).appendingPathComponent(def.file)
                    if FileManager.default.fileExists(atPath: p) { found = p; break }
                }
                if found.isEmpty, let brew = brewQtoolLibPath() {
                    let p = (brew as NSString).appendingPathComponent(def.file)
                    if FileManager.default.fileExists(atPath: p) { found = p }
                }
                filePath = found
            }
            guard !filePath.isEmpty, let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)) else {
                continue
            }
            if let json = try? MenuJSON.decode(from: data, type: def.type) {
                loaded.append(MenuSource(
                    id: "\(def.file):\(def.type)",
                    displayName: def.name,
                    jsonPath: filePath,
                    categoryType: def.type,
                    categories: json.categories,
                    isUserAdded: def.isUserAdded
                ))
            }
        }

        if loaded.isEmpty {
            errorMessage = "❌ 未加载到任何菜单源"
            return
        }

        menuSources = loaded
        selectedSourceId = loaded[0].id
        basePath = resourcesDir
    }

    func defaultMenuName(fromFile file: String) -> String {
        ((file as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    func readBundleMenuSources() -> [[String: String]]? {
        let infoPath = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist").path
        if let root = NSDictionary(contentsOfFile: infoPath) as? [String: Any],
           let arr = root["QBMenuSources"] as? [[String: String]] {
            return arr
        }
        if let dict = Bundle.main.infoDictionary,
           let arr = dict["QBMenuSources"] as? [[String: String]] {
            return arr
        }
        return nil
    }

    func renameSource(_ src: MenuSource, to rawName: String) {
        let newName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != src.displayName else { return }
        persistNameToInfoPlist(jsonPath: src.jsonPath, categoryType: src.categoryType, newName: newName)
        menuSources = menuSources.map { s in
            guard s.id == src.id else { return s }
            return MenuSource(id: s.id, displayName: newName, jsonPath: s.jsonPath,
                              categoryType: s.categoryType, categories: s.categories,
                              isUserAdded: s.isUserAdded)
        }
    }

    @discardableResult
    func persistNameToInfoPlist(jsonPath: String, categoryType: String, newName: String) -> Bool {
        let infoURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: infoURL.path),
              var root = NSDictionary(contentsOf: infoURL) as? [String: Any],
              var sources = root["QBMenuSources"] as? [[String: String]] else {
            return false
        }
        var changed = false
        for i in sources.indices where sources[i]["file"] == jsonPath && sources[i]["type"] == categoryType {
            sources[i]["name"] = newName
            changed = true
            break
        }
        guard changed else { return false }
        root["QBMenuSources"] = sources
        return (root as NSDictionary).write(to: infoURL, atomically: true)
    }

    func addSource(file: String, type: String, name: String) -> Bool {
        let finalName = name.isEmpty ? defaultMenuName(fromFile: file) : name
        guard persistAddToInfoPlist(file: file, type: type, name: finalName) else { return false }
        loadConfig()
        selectedSourceId = "\(file):\(type)"
        return true
    }

    func persistAddToInfoPlist(file: String, type: String, name: String) -> Bool {
        let infoURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: infoURL.path),
              var root = NSDictionary(contentsOf: infoURL) as? [String: Any] else {
            return false
        }
        var sources = (root["QBMenuSources"] as? [[String: String]]) ?? []
        if sources.contains(where: { $0["file"] == file && $0["type"] == type }) {
            return false
        }
        sources.append(["file": file, "type": type, "name": name, "origin": "user"])
        root["QBMenuSources"] = sources
        return (root as NSDictionary).write(to: infoURL, atomically: true)
    }

    func deleteSource(_ src: MenuSource) {
        guard src.isUserAdded else { return }
        guard persistRemoveFromInfoPlist(file: src.jsonPath, type: src.categoryType) else { return }
        loadConfig()
    }

    func persistRemoveFromInfoPlist(file: String, type: String) -> Bool {
        let infoURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: infoURL.path),
              var root = NSDictionary(contentsOf: infoURL) as? [String: Any],
              var sources = root["QBMenuSources"] as? [[String: String]] else {
            return false
        }
        let before = sources.count
        sources.removeAll { $0["file"] == file && $0["type"] == type && $0["origin"] == "user" }
        guard sources.count != before else { return false }
        root["QBMenuSources"] = sources
        return (root as NSDictionary).write(to: infoURL, atomically: true)
    }

    func brewQtoolLibPath() -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        task.arguments = ["--prefix", "qtool"]
        let pipe = Pipe()
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let prefix = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !prefix.isEmpty else { return nil }
        return (prefix as NSString).appendingPathComponent("lib")
    }

    func findResource(_ name: String, near base: String) -> String? {
        let candidates = [
            (base as NSString).appendingPathComponent("gui/\(name)"),
            (base as NSString).appendingPathComponent(name),
            ((base as NSString).deletingLastPathComponent as NSString).appendingPathComponent("Resources/\(name)"),
        ]
        for p in candidates {
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    func runQtoolAction(_ action: String) {
        guard let wrapper = findResource("qtool_run_action.sh", near: basePath)
                ?? findResource("qtool_run_action.sh", near: binDir) else {
            errorMessage = "❌ 找不到 qtool_run_action.sh"
            return
        }

        // 脚本目录优先用 brew lib（已有的安装），让 qtool_run_action.sh 能找到对应脚本，且是库可正常执行
        let scriptDir = brewQtoolLibPath() ?? basePath
        let scriptContent = "clear\nsh \(wrapper) \"\(scriptDir)\" \"\(action)\"\n"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("qtool_run.command")
        try? scriptContent.write(to: tempURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempURL.path)
        NSWorkspace.shared.open(tempURL)
    }

    func shouldUseTerminal(_ item: MenuItemData) -> Bool {
        item.execMode == "inNewTabExec" || item.execMode == "inNewTabEdit"
    }

    // 检查命令中是否引用了 source 环境变量（如 $QBASE_CUSTOM_MENU）。
    // zsh -l -c 不会 source ~/.zshrc，这些变量在静默执行时不可用，
    // 需要走 Terminal.app 才能正常解析。后续若改用交互式 shell 或注入 env 可移除此方法。
    func commandHasSourceEnvRef(_ command: String) -> Bool {
        command.contains("$QBASE_CUSTOM_MENU")
    }

    func runInTerminal(_ item: MenuItemData) {
        let escaped = item.action
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        let mode = item.execMode ?? "inNewTabExec"
        if mode == "inNewTabEdit" {
            script = """
            tell application "Terminal"
                activate
                set cmd to "\(escaped)"
                set fullCmd to "print -z " & quoted form of cmd
                if (count of windows) is 0 then
                    do script fullCmd
                else
                    do script fullCmd in window 1
                end if
            end tell
            """
        } else {
            script = """
            tell application "Terminal"
                activate
                if (count of windows) is 0 then
                    do script "\(escaped)"
                else
                    do script "\(escaped)" in window 1
                end if
            end tell
            """
        }
        let task = Process()
        task.launchPath = "/usr/bin/osascript"
        task.arguments = ["-e", script]
        try? task.run()
    }

    func runCommand(_ command: String) {
        let task = Process()
        task.launchPath = "/bin/zsh"
        task.arguments = ["-l", "-c", command]
        let outPipe = Pipe()
        let errPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = errPipe
        do {
            try task.run()
        } catch {
            showCommandError("执行失败: \(error.localizedDescription)", command: command, detail: "")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            task.waitUntilExit()
            let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = err.isEmpty ? out : err
            let lower = detail.lowercased()
            let looksLikeError = task.terminationStatus != 0
                || lower.contains("no matches found")
                || lower.contains("command not found")
                || lower.contains("permission denied")
                || lower.contains("no such file or directory")
            guard looksLikeError else { return }
            DispatchQueue.main.async {
                self.showCommandError("命令执行失败（退出码: \(task.terminationStatus)）", command: command, detail: detail)
            }
        }
    }

    func showCommandError(_ title: String, command: String, detail: String) {
        var message = title
        if !detail.isEmpty {
            message += "\n\n\(detail)"
        }
        if detail.contains("no matches found") || ((command.contains("&") || command.contains("?")) && detail.contains("zsh")) {
            message += "\n\n建议：URL 或含 & ? 空格 等特殊字符的参数请加引号，例如：\nopen 'https://example.com?a=1&b=2'"
        }
        let alert = NSAlert()
        alert.messageText = "执行失败"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    func restartApp() {
        loadConfig()
    }

}

// MARK: - Action Row
struct ActionRowView: View {
    let item: MenuItemData
    let isExecuted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(iconForAction(item.name))
                    .font(.body)
                Text(item.name)
                    .font(.body.monospaced().bold())
                    .lineLimit(1)
                Text("— \(item.des)")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if isExecuted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Category Index
struct CategoryIndexView: View {
    let categories: [CategoryData]
    @Binding var selectedCategory: String?

    var body: some View {
        VStack(spacing: 0) {
            rowView(
                label: "全部",
                count: categories.reduce(0) { $0 + $1.categoryValues.count },
                isSelected: selectedCategory == nil
            )
            .onTapGesture { selectedCategory = nil }

            ForEach(categories) { cat in
                rowView(
                    label: cat.categoryId,
                    count: cat.categoryValues.count,
                    isSelected: selectedCategory == cat.categoryId
                )
                .onTapGesture { selectedCategory = cat.categoryId }
            }
        }
        .frame(width: 110)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.trailing, 6)
    }

    func rowView(label: String, count: Int, isSelected: Bool) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.caption)
            Spacer()
            Text("\(count)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .foregroundStyle(isSelected ? .white : .secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(isSelected ? Color.accentColor : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
    }
}

// MARK: - Icon Mapping
func iconForAction(_ name: String) -> String {
    switch name {
    case "docHome", "docVersionPlan", "docWorkPlan", "docTodoBug":
        return "📄"
    case "custom_website", "recommend_website":
        return "🌐"
    case "gitBranch", "goGitRefsRemotes":
        return "🌿"
    case "createJsonFile", "updateJsonFile", "noPackBranch":
        return "📋"
    case "gitCommitMessage":
        return "✏️"
    case "rebaseCheck", "rebaseHook":
        return "🔄"
    case "updatePageKey":
        return "📊"
    case "jenkins":
        return "📦"
    case "signApk":
        return "🔏"
    case "goPP":
        return "📱"
    case "uploadDSYM":
        return "📈"
    case "deal_custom_script":
        return "⚙️"
    default:
        return "⚡"
    }
}

// MARK: - Menu Sources Settings
private func resignTextFieldFocus() {
    NSApp.keyWindow?.makeFirstResponder(nil)
}

struct MenuSourcesSettingsView: View {
    let sources: [MenuSource]
    let onRename: (MenuSource, String) -> Void
    let onAdd: (String, String, String) -> Bool
    let onDelete: (MenuSource) -> Void
    @State private var showAdd = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("菜单源设置")
                    .font(.headline)
                Spacer()
                Button("添加菜单") { showAdd = true }
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()

            if sources.isEmpty {
                Spacer()
                Text("当前没有已加载的菜单源")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(sources) { src in
                                SourceCardView(
                                    src: src,
                                    onRename: { newName in onRename(src, newName) },
                                    onDelete: src.isUserAdded ? { onDelete(src) } : nil
                                )
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                        .background(
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { resignTextFieldFocus() }
                        )
                    }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 340)
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { resignTextFieldFocus() }
        )
        .sheet(isPresented: $showAdd) {
            AddSourceSheet(onAdd: onAdd)
        }
    }
}

struct SourceCardView: View {
    let src: MenuSource
    let onRename: (String) -> Void
    let onDelete: (() -> Void)?
    @State private var name: String
    @State private var confirmDelete = false

    init(src: MenuSource, onRename: @escaping (String) -> Void, onDelete: (() -> Void)? = nil) {
        self.src = src
        self.onRename = onRename
        self.onDelete = onDelete
        _name = State(initialValue: src.displayName)
    }

    private var exists: Bool {
        FileManager.default.fileExists(atPath: src.jsonPath)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("菜单名：")
                    .foregroundStyle(.secondary)
                TextField("菜单名", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { commit() }
                Button("保存") { commit() }
                    .disabled(trimmedName.isEmpty || trimmedName == src.displayName)
                if !exists {
                    Text("文件不存在")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if let onDelete {
                    Button {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                    .help("删除此菜单（用户新增）")
                    .alert("删除菜单源？", isPresented: $confirmDelete) {
                        Button("删除", role: .destructive) { onDelete() }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("将从 Qtool.app 的菜单源中移除「\(src.displayName)」。")
                    }
                }
            }
            HStack(spacing: 6) {
                Text("菜单来源：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: src.jsonPath))
                } label: {
                    Text(src.jsonPath)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.link)
                .help("打开 JSON 文件")
                Text("key: \(src.categoryType)")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                    .fixedSize()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .controlBackgroundColor)
                .contentShape(Rectangle())
                .onTapGesture { resignTextFieldFocus() }
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func commit() {
        let trimmed = trimmedName
        guard !trimmed.isEmpty else { name = src.displayName; return }
        guard trimmed != src.displayName else { return }
        onRename(trimmed)
        name = trimmed
    }
}

// MARK: - Add Source
struct AddSourceSheet: View {
    let onAdd: (String, String, String) -> Bool
    @Environment(\.dismiss) private var dismiss

    @State private var filePath = ""
    @State private var keys: [String] = []
    @State private var selectedKey = ""
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("添加菜单")
                .font(.headline)

            HStack(spacing: 6) {
                Text("菜单来源的 json 文件：")
                    .foregroundStyle(.secondary)
                Text(filePath.isEmpty ? "（未选择）" : filePath)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(filePath.isEmpty ? .tertiary : .primary)
                Spacer()
                Button("选择文件…") { chooseFile() }
            }

            HStack(spacing: 6) {
                Text("菜单来源 json 文件里的哪个 key：")
                    .foregroundStyle(.secondary)
                if keys.isEmpty {
                    Text("（选择文件后自动读取）")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    Picker("", selection: $selectedKey) {
                        ForEach(keys, id: \.self) { k in
                            Text(k).tag(k)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            }

            HStack(spacing: 6) {
                Text("菜单名：")
                    .foregroundStyle(.secondary)
                TextField("菜单名", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("添加") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(filePath.isEmpty || selectedKey.isEmpty)
            }
        }
        .padding(16)
        .frame(minWidth: 520)
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadKeys(from: url)
        }
    }

    func loadKeys(from url: URL) {
        error = nil
        filePath = url.path
        name = (url.lastPathComponent as NSString).deletingPathExtension
        keys = detectKeys(at: url)
        selectedKey = keys.first ?? ""
        if keys.isEmpty {
            error = "该 JSON 没有可用的菜单 key（顶层需为分类数组）"
        }
    }

    func detectKeys(at url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        return obj.keys.filter { obj[$0] is [Any] }.sorted()
    }

    func add() {
        guard !filePath.isEmpty, !selectedKey.isEmpty else { return }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              (try? MenuJSON.decode(from: data, type: selectedKey)) != nil else {
            error = "该文件无法按 key「\(selectedKey)」解析为菜单"
            return
        }
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if onAdd(filePath, selectedKey, finalName) {
            dismiss()
        } else {
            error = "添加失败：已存在相同文件+key，或无法写入 Info.plist（需在 .app 中运行）"
        }
    }
}
