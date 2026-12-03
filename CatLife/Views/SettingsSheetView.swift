import SwiftUI
import CatGameCore

/// Settings menu with second-level pages, mirroring the WeChat `settingsSheet` structure:
/// 声音 · 通用 · 存档 · 关于 (+ Debug-only 测试).
struct SettingsSheetView: View {
    enum Page: Hashable {
        case sound
        case catNames
        case language
        case save
        case releases
        case privacy
    }

    @Bindable var store: DiaryAppStore
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Page] = []
    @State private var audioDraft: AudioSettings = AudioSettings()
    @State private var confirmReset = false
    @State private var openingAdPrivacy = false

    static let supportEmail = URL(string: "mailto:brodstem@protonmail.com")!

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    group(GameStrings.text("settings.group.sound")) {
                        navRow(.sound, symbol: "music.note", tint: RoomTheme.coral,
                               title: GameStrings.text("settings.row.audio"), value: audioSummary,
                               id: "settingsSoundRow")
                    }

                    group(GameStrings.text("settings.group.general")) {
                        navRow(.catNames, symbol: "pencil.line", tint: RoomTheme.coral,
                               title: GameStrings.text("settings.row.catNames"), value: catNamesSummary,
                               id: "settingsCatNamesRow")
                        navRow(.language, symbol: "globe", tint: RoomTheme.sky,
                               title: GameStrings.text("settings.language"), value: languageLabel(store.state.settings.language),
                               id: "settingsLanguageRow")
                    }

                    group(GameStrings.text("settings.group.save")) {
                        navRow(.save, symbol: "externaldrive.fill", tint: RoomTheme.woodDeep,
                               title: GameStrings.text("settings.row.saveLocal"),
                               value: saveStatusRowValue,
                               id: "settingsSaveRow")
                        Button {
                            confirmReset = true
                        } label: {
                            rowLabel(symbol: "arrow.counterclockwise", tint: RoomTheme.coralDeep,
                                     title: GameStrings.text("settings.reset"), value: nil, danger: true, chevron: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settingsResetRow")
                    }

                    group(GameStrings.text("settings.group.about")) {
                        navRow(.releases, symbol: "sparkles", tint: RoomTheme.gold,
                               title: GameStrings.text("settings.releases"), value: AppVersion.current.version,
                               id: "settingsReleasesRow")
                        navRow(.privacy, symbol: "hand.raised.fill", tint: RoomTheme.mint,
                               title: GameStrings.text("privacy.title"), value: nil,
                               id: "settingsPrivacyRow")
                        if store.isAdPrivacyOptionsRequired {
                            Button {
                                guard !openingAdPrivacy else { return }
                                openingAdPrivacy = true
                                Task {
                                    await store.openAdPrivacyOptions()
                                    openingAdPrivacy = false
                                }
                            } label: {
                                rowLabel(symbol: "slider.horizontal.3", tint: RoomTheme.sky,
                                         title: GameStrings.text("settings.row.adPrivacy"), value: nil,
                                         danger: false, chevron: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(openingAdPrivacy)
                            .accessibilityIdentifier("settingsAdPrivacyRow")
                        }
                        Link(destination: Self.supportEmail) {
                            rowLabel(symbol: "envelope.fill", tint: RoomTheme.lilac,
                                     title: GameStrings.text("settings.row.contact"), value: nil, danger: false, chevron: true)
                        }
                        .buttonStyle(.plain)
                    }

                    #if DEBUG
                    group(GameStrings.text("settings.group.test")) {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(isOn: $store.adsEnabled) {
                                HStack(spacing: 12) {
                                    GameIconTile(symbol: "play.rectangle.fill", tint: RoomTheme.secondary,
                                                 background: RoomTheme.secondary.opacity(0.14), size: 32)
                                    Text(GameStrings.text("settings.adDebug"))
                                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                }
                            }
                            .tint(RoomTheme.coral)
                            Text(GameStrings.text("settings.adDebugDesc"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(RoomTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 44)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(isOn: $store.debugFestivalPreview) {
                                HStack(spacing: 12) {
                                    GameIconTile(symbol: "snowflake", tint: Color(red: 0.706, green: 0.325, blue: 0.357),
                                                 background: Color(red: 0.706, green: 0.325, blue: 0.357).opacity(0.14), size: 32)
                                    Text(GameStrings.text("settings.festivalPreview"))
                                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                }
                            }
                            .tint(RoomTheme.coral)
                            .accessibilityIdentifier("settingsFestivalPreviewToggle")
                            Text(GameStrings.text("settings.festivalPreviewDesc"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(RoomTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 44)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    #endif

                    Text(AppVersion.current.localizedDisplay)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(RoomTheme.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.done")) {
                        store.audio.endMusicPreview()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(RoomTheme.coralDeep)
                }
            }
            .navigationDestination(for: Page.self) { page in
                destination(page)
            }
            .onAppear {
                audioDraft = store.state.settings.audio
            }
            .onDisappear {
                store.audio.endMusicPreview()
            }
            .alert(GameStrings.text("settings.resetConfirmTitle"), isPresented: $confirmReset) {
                Button(GameStrings.text("common.cancel"), role: .cancel) {}
                Button(GameStrings.text("common.confirm"), role: .destructive) {
                    store.resetProgress()
                    dismiss()
                }
            } message: {
                Text(GameStrings.text("settings.resetConfirmMessage"))
            }
        }
        .tint(RoomTheme.coralDeep)
    }

    // MARK: - Second-level pages

    @ViewBuilder
    private func destination(_ page: Page) -> some View {
        switch page {
        case .sound:
            ScrollView {
                SettingsSoundPage(
                    settings: $audioDraft,
                    track: store.audio.currentTrack,
                    musicPlaying: store.audio.musicPlaying,
                    saving: store.isSaving,
                    previewDisabled: false,
                    onChange: { store.updateAudioSettings(audioDraft, commit: false) },
                    onCommit: { store.updateAudioSettings(audioDraft, commit: true) },
                    onMusicPreview: { store.audio.toggleMusicPreview() },
                    onEffectsPreview: { store.audio.play(.merge, userInitiated: true) },
                    onCatPreview: { store.audio.play(.catHappy, userInitiated: true) }
                )
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("settings.row.audio"))
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { store.audio.endMusicPreview() }

        case .catNames:
            CatNamesEditorContent(store: store, initialCat: store.effectiveSelectedCatID, dismissOnSave: false)
                .navigationTitle(GameStrings.text("settings.row.catNames"))
                .navigationBarTitleDisplayMode(.inline)

        case .language:
            ScrollView {
                VStack(spacing: 8) {
                    ForEach([GameLanguage?.none, .simplifiedChinese, .traditionalChinese, .english], id: \.self) { lang in
                        Button {
                            store.updateLanguage(lang)
                        } label: {
                            HStack {
                                Text(languageLabel(lang))
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(RoomTheme.ink)
                                Spacer()
                                if store.state.settings.language == lang {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(RoomTheme.coral)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)
                            .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(store.state.settings.language == lang ? RoomTheme.coral : RoomTheme.wood.opacity(0.5),
                                            lineWidth: store.state.settings.language == lang ? 1.6 : 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(store.state.settings.language == lang ? .isSelected : [])
                    }
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("settings.language"))
            .navigationBarTitleDisplayMode(.inline)

        case .save:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PaperCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(GameStrings.text("settings.row.saveLocal"), systemImage: "iphone")
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(RoomTheme.ink)
                            Text(GameStrings.text("settings.save.desc"))
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    PaperCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                switch store.saveHealth {
                                case .saved:
                                    Image(systemName: "checkmark.seal.fill")
                                        .foregroundStyle(RoomTheme.mint)
                                    Text(GameStrings.text("settings.save.ok"))
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                case .saving:
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(RoomTheme.coralDeep)
                                    Text(GameStrings.text("common.saving"))
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                case .failed(let message):
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(RoomTheme.coralDeep)
                                    Text(message)
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .accessibilityIdentifier("settingsSaveHealthStatus")
                            Text(GameStrings.format("settings.save.lastSaved", lastSavedText))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                            if case .failed = store.saveHealth {
                                Button(GameStrings.text("save.retry")) {
                                    store.retrySaveNow()
                                }
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .buttonStyle(WarmButtonStyle())
                                .padding(.top, 4)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("settings.row.saveLocal"))
            .navigationBarTitleDisplayMode(.inline)

        case .releases:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(AppRelease.recent) { release in
                        PaperCard {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(GameStrings.format("settings.versionFormat", release.version, "\(release.build)"))
                                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.coralDeep)
                                    Spacer()
                                    Text(release.localizedDate)
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(RoomTheme.secondary)
                                }
                                let titleKey = "release.\(release.build).title"
                                let bodyKey = "release.\(release.build).body"
                                if GameStrings.text(titleKey) != titleKey {
                                    Text(GameStrings.text(titleKey))
                                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                                        .foregroundStyle(RoomTheme.ink)
                                }
                                if GameStrings.text(bodyKey) != bodyKey {
                                    Text(GameStrings.text(bodyKey))
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(RoomTheme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(RoomTheme.cream.ignoresSafeArea())
            .navigationTitle(GameStrings.text("settings.releases"))
            .navigationBarTitleDisplayMode(.inline)

        case .privacy:
            PrivacySummaryView()
        }
    }

    // MARK: - Rows

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                .foregroundStyle(RoomTheme.secondary)
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 6) {
                content()
            }
        }
    }

    private func navRow(_ page: Page, symbol: String, tint: Color, title: String, value: String?, id: String) -> some View {
        NavigationLink(value: page) {
            rowLabel(symbol: symbol, tint: tint, title: title, value: value, danger: false, chevron: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func rowLabel(symbol: String, tint: Color, title: String, value: String?, danger: Bool, chevron: Bool) -> some View {
        HStack(spacing: 12) {
            GameIconTile(symbol: symbol, tint: tint, background: tint.opacity(0.14), size: 32)
            Text(title)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(danger ? RoomTheme.coralDeep : RoomTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            if let value {
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(RoomTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RoomTheme.secondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(RoomTheme.wood.opacity(0.45), lineWidth: 1))
        .contentShape(Rectangle())
    }

    // MARK: - Values

    private var audioSummary: String {
        let audio = store.state.settings.audio
        let on = GameStrings.text("settings.on")
        let off = GameStrings.text("settings.off")
        return GameStrings.format("settings.value.audio", audio.musicEnabled ? on : off, audio.effectsEnabled ? on : off)
    }

    private var catNamesSummary: String {
        if store.hasXueqiu {
            return "\(store.displayName(for: .xiaoju)) · \(store.displayName(for: .xueqiu))"
        }
        return store.displayName(for: .xiaoju)
    }

    private func languageLabel(_ lang: GameLanguage?) -> String {
        switch lang {
        case .none: GameStrings.text("settings.langSystem")
        case .simplifiedChinese: GameStrings.text("settings.langZH")
        case .traditionalChinese: GameStrings.text("settings.langZHT")
        case .english: GameStrings.text("settings.langEN")
        }
    }

    private var saveStatusRowValue: String {
        switch store.saveHealth {
        case .saved: GameStrings.text("settings.save.ok")
        case .saving: GameStrings.text("common.saving")
        case .failed: GameStrings.text("settings.save.pending")
        }
    }

    private var lastSavedText: String {
        guard let date = store.lastPersistedAt else {
            return GameStrings.text("settings.save.notYet")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: GameLocalization.shared.language.rawValue)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Custom Cat Naming Sheet & Editor (v1.2.0 M1)

struct CatRenameSheetView: View {
    @Bindable var store: DiaryAppStore
    let initialCat: CatID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CatNamesEditorContent(
                store: store,
                initialCat: initialCat,
                dismissOnSave: true,
                onDismiss: { dismiss() }
            )
            .navigationTitle(GameStrings.text("catRename.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(GameStrings.text("common.close")) { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(RoomTheme.coralDeep)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(RoomTheme.coralDeep)
    }
}

enum CatRenameDraftResolution {
    struct Outcome: Equatable {
        let nextDraft: String
        let shouldDismiss: Bool
    }

    static func resolveAfterSave(
        submitted: String,
        currentDraft: String,
        selectedCat: CatID,
        targetCat: CatID,
        persistedName: String?,
        saved: Bool,
        dismissOnSave: Bool,
        isViewActive: Bool = true
    ) -> Outcome {
        let draftUnchanged = (selectedCat == targetCat && currentDraft == submitted)
        let nextDraft = (isViewActive && draftUnchanged) ? (persistedName ?? "") : currentDraft
        return Outcome(nextDraft: nextDraft, shouldDismiss: isViewActive && saved && dismissOnSave && draftUnchanged)
    }
}

struct CatNamesEditorContent: View {
    @Bindable var store: DiaryAppStore
    let initialCat: CatID
    let dismissOnSave: Bool
    var onDismiss: (() -> Void)? = nil

    @State private var selectedCat: CatID
    @State private var draftName: String = ""
    @State private var isSavingName = false
    @State private var isViewActive = true
    @State private var activeSaveTask: Task<Void, Never>?
    @State private var inlineNotice: String?
    @State private var inlineNoticeTask: Task<Void, Never>?

    init(
        store: DiaryAppStore,
        initialCat: CatID,
        dismissOnSave: Bool,
        onDismiss: (() -> Void)? = nil
    ) {
        self.store = store
        self.initialCat = initialCat
        self.dismissOnSave = dismissOnSave
        self.onDismiss = onDismiss
        let resolved: CatID = (initialCat == .xueqiu && !store.hasXueqiu) ? .xiaoju : initialCat
        _selectedCat = State(initialValue: resolved)
        _draftName = State(initialValue: store.state.cats[resolved]?.customName ?? "")
    }

    private var currentCustomName: String? {
        store.state.cats[selectedCat]?.customName
    }

    private var normalizedDraft: String? {
        DiaryCatState.normalizeCustomName(draftName)
    }

    private var sanitizedLength: Int {
        DiaryCatState.sanitizedNameLength(draftName)
    }

    private var needsSaveRetry: Bool {
        store.hasUnpersistedCatName(for: selectedCat) && normalizedDraft == currentCustomName && store.saveError != nil
    }

    private var canSave: Bool {
        !isSavingName && (normalizedDraft != currentCustomName || store.hasUnpersistedCatName(for: selectedCat))
    }

    private var saveButtonTitle: String {
        if isSavingName {
            return GameStrings.text("common.saving")
        }
        if needsSaveRetry {
            return GameStrings.text("save.retry")
        }
        return GameStrings.text("catRename.save")
    }

    private var avatarAssetName: String {
        if selectedCat == .xueqiu {
            return CatHomePose.happy.assetName(cat: .xueqiu)
        }
        let stage = CatGrowthStage.stage(forLevel: store.state.primaryCat.level)
        return CatHomePose.happy.assetName(stage: stage, cat: .xiaoju)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if store.hasXueqiu {
                    HStack(spacing: 8) {
                        catTabButton(.xiaoju)
                        catTabButton(.xueqiu)
                    }
                }

                VStack(spacing: 14) {
                    Image(avatarAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 92, height: 92)
                        .padding(8)
                        .background(
                            (selectedCat == .xueqiu ? RoomTheme.paleMint : RoomTheme.paleCoral).opacity(0.65),
                            in: Circle()
                        )

                    VStack(spacing: 4) {
                        Text(store.displayName(for: selectedCat))
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .foregroundStyle(RoomTheme.ink)
                        Text(GameStrings.format("catRename.defaultLabel", GameStrings.defaultCatName(selectedCat)))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(RoomTheme.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        TextField(
                            GameStrings.text("catRename.placeholder"),
                            text: $draftName
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.ink)
                        .submitLabel(.done)
                        .onSubmit {
                            if canSave {
                                saveCurrentDraft()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(RoomTheme.cream, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(RoomTheme.wood.opacity(0.8), lineWidth: 1.2)
                        )
                        .accessibilityIdentifier("catRenameField")

                        HStack {
                            Text(GameStrings.text("catRename.subtitle"))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(RoomTheme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(GameStrings.format("catRename.charCount", sanitizedLength, DiaryCatState.maxCustomNameLength))
                                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(
                                    sanitizedLength > DiaryCatState.maxCustomNameLength ? RoomTheme.coralDeep : RoomTheme.secondary
                                )
                        }
                    }

                    HStack(spacing: 12) {
                        Button(GameStrings.text("catRename.resetDefault")) {
                            resetCurrentCat()
                        }
                        .buttonStyle(SoftPaperButtonStyle())
                        .frame(maxWidth: .infinity)
                        .disabled(isSavingName || (currentCustomName == nil && draftName.isEmpty && !store.hasUnpersistedCatName(for: selectedCat)))
                        .accessibilityIdentifier("catRenameResetButton")

                        Button(saveButtonTitle) {
                            saveCurrentDraft()
                        }
                        .buttonStyle(WarmButtonStyle())
                        .frame(maxWidth: .infinity)
                        .disabled(!canSave)
                        .accessibilityIdentifier("catRenameSaveButton")
                    }
                }
                .padding(18)
                .background(RoomTheme.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(RoomTheme.wood.opacity(0.6), lineWidth: 1.1)
                )

                if !store.hasXueqiu {
                    HStack(spacing: 8) {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(RoomTheme.secondary)
                        Text(GameStrings.text("catRename.xueqiuLockedHint"))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(RoomTheme.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoomTheme.paper.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(RoomTheme.cream.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let notice = inlineNotice {
                HStack(spacing: 8) {
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(RoomTheme.coral)
                    Text(notice)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomTheme.ink)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(WarmGlassBackground(cornerRadius: 18, tintOpacity: 0.96))
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: inlineNotice)
        .onAppear {
            isViewActive = true
        }
        .onChange(of: selectedCat) { _, next in
            draftName = store.state.cats[next]?.customName ?? ""
        }
        .onDisappear {
            isViewActive = false
            activeSaveTask?.cancel()
            activeSaveTask = nil
            inlineNoticeTask?.cancel()
            inlineNoticeTask = nil
        }
    }

    private func catTabButton(_ id: CatID) -> some View {
        let active = selectedCat == id
        return Button {
            selectedCat = id
        } label: {
            Text(store.displayName(for: id))
                .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                .foregroundStyle(active ? .white : RoomTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .padding(.horizontal, 10)
                .background(
                    active ? (id == .xueqiu ? RoomTheme.mint : RoomTheme.coral) : RoomTheme.paper,
                    in: Capsule()
                )
                .overlay(Capsule().stroke(active ? .clear : RoomTheme.wood.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isSavingName)
        .accessibilityIdentifier("catRenameTab_\(id.rawValue)")
    }

    private func saveCurrentDraft() {
        guard !isSavingName else { return }
        let targetCat = selectedCat
        let submitted = draftName
        let normalizedTarget = DiaryCatState.normalizeCustomName(submitted)
        isSavingName = true
        activeSaveTask?.cancel()
        activeSaveTask = Task {
            let saved = await store.saveCatRename(targetCat, to: submitted)
            guard !Task.isCancelled, isViewActive else { return }
            activeSaveTask = nil
            isSavingName = false
            let outcome = CatRenameDraftResolution.resolveAfterSave(
                submitted: submitted,
                currentDraft: draftName,
                selectedCat: selectedCat,
                targetCat: targetCat,
                persistedName: store.state.cats[targetCat]?.customName,
                saved: saved,
                dismissOnSave: dismissOnSave,
                isViewActive: isViewActive
            )
            draftName = outcome.nextDraft
            if outcome.shouldDismiss {
                onDismiss?()
            } else if saved {
                let notice = normalizedTarget.map { GameStrings.format("catRename.savedNotice", $0) }
                    ?? GameStrings.format("catRename.resetNotice", GameStrings.defaultCatName(targetCat))
                showInlineNotice(notice)
            } else {
                showInlineNotice(store.saveError ?? GameStrings.text("save.writeFailed"))
            }
        }
    }

    private func resetCurrentCat() {
        guard !isSavingName else { return }
        let targetCat = selectedCat
        draftName = ""
        let submitted = ""
        isSavingName = true
        activeSaveTask?.cancel()
        activeSaveTask = Task {
            let saved = await store.saveCatRename(targetCat, to: nil)
            guard !Task.isCancelled, isViewActive else { return }
            activeSaveTask = nil
            isSavingName = false
            let outcome = CatRenameDraftResolution.resolveAfterSave(
                submitted: submitted,
                currentDraft: draftName,
                selectedCat: selectedCat,
                targetCat: targetCat,
                persistedName: store.state.cats[targetCat]?.customName,
                saved: saved,
                dismissOnSave: dismissOnSave,
                isViewActive: isViewActive
            )
            draftName = outcome.nextDraft
            if outcome.shouldDismiss {
                onDismiss?()
            } else if saved {
                showInlineNotice(GameStrings.format("catRename.resetNotice", GameStrings.defaultCatName(targetCat)))
            } else {
                showInlineNotice(store.saveError ?? GameStrings.text("save.writeFailed"))
            }
        }
    }

    private func showInlineNotice(_ message: String) {
        inlineNoticeTask?.cancel()
        inlineNotice = message
        inlineNoticeTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            inlineNotice = nil
        }
    }
}
