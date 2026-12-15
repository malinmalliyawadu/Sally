import SallyCore
import SwiftUI
import UniformTypeIdentifiers

/// The Google Maps import: the app's one screen with instructions. Reached from Search
/// (before anything is imported), from Your places, and from Settings.
///
/// It walks one `GoogleImportSession` through explain, pick, read, review, save and done.
/// Nothing is stored until Malin taps Import on the review. Each phase swaps in with a
/// short crossfade and lift; under Reduce Motion, a crossfade only.
///
/// When it is done, "See them" asks for Your places in Search (`AppModel.show(_:route:)`),
/// which closes whatever sheet the import is in, from Search or from Settings alike.
struct GoogleMapsImportView: View {
    @State private var session = GoogleImportSession()
    @State private var picking = false
    @State private var autoImported = false
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let takeoutURL = URL(string: "https://takeout.google.com")!

    var body: some View {
        ZStack {
            phaseView
                .id(session.phase.step)
                .transition(reduceMotion
                    ? .opacity
                    : .asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 10)),
                        removal: .opacity.animation(Motion.exit)
                    ))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.adaptive(Motion.enter, reduceMotion: reduceMotion), value: session.phase.step)
        .background(Color.ground)
        .barTitle("Import")
        .navigationBarBackButtonHidden(isBusy)
        .fileImporter(
            isPresented: $picking,
            allowedContentTypes: [.zip, .folder, .commaSeparatedText, .json],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { session.read(urls) }
        }
        .onAppear(perform: applyLaunchOptions)
        .onChange(of: session.phase.step) { _, _ in autoImportIfAsked() }
    }

    private var isBusy: Bool {
        switch session.phase {
        case .reading, .saving: true
        default: false
        }
    }

    @ViewBuilder
    private var phaseView: some View {
        switch session.phase {
        case .start:
            ImportExplainer(
                importedCount: store.importedPinCount(),
                openTakeout: { openURL(Self.takeoutURL) },
                choose: { picking = true }
            )
        case .reading:
            ImportWorkingView(title: "Reading your export", detail: "Looking for your lists and starred places", progress: nil)
        case .review(let review):
            ImportReviewView(review: review, session: session, chooseAgain: { picking = true })
        case .nothingFound(let review):
            ImportProblemView(
                title: "No saved places in this export",
                message: review.missingProductAdvice,
                openTakeout: { openURL(Self.takeoutURL) },
                chooseAgain: { picking = true }
            )
        case .failed(let failure):
            ImportProblemView(
                title: failure.title, message: failure.message,
                openTakeout: { openURL(Self.takeoutURL) },
                chooseAgain: { picking = true }
            )
        case .saving(let progress, let total):
            ImportWorkingView(
                title: "Saving \(total.formatted()) \(total == 1 ? "place" : "places")",
                detail: progress == .saving ? "Writing them to this iPhone" : "Matching them with places already in Sally",
                progress: progress
            )
        case .done(let outcome):
            ImportDoneView(outcome: outcome, importMore: { session.reset() })
        }
    }

    private func applyLaunchOptions() {
        #if DEBUG
        let paths = LaunchOptions.current.importPaths
        guard !paths.isEmpty, case .start = session.phase, !autoImported else { return }
        session.read(paths.map { URL(fileURLWithPath: $0) }, securityScoped: false)
        #endif
    }

    private func autoImportIfAsked() {
        #if DEBUG
        guard LaunchOptions.current.importAuto, !autoImported, case .review = session.phase else { return }
        autoImported = true
        session.commit()
        #endif
    }
}

// MARK: - Explainer

/// How to export from Google Takeout: Sally on an ink panel with what this is for, then three
/// numbered steps down one line, with the one primary action at the bottom.
private struct ImportExplainer: View {
    let importedCount: Int
    let openTakeout: () -> Void
    let choose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Bring your Google Maps places")
                        .lettering(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your Want to go list, favourites and starred places, nearest first wherever Sally is, with or without signal.")
                        .font(.body)
                        .foregroundStyle(Color.paperDim)
                        .fixedSize(horizontal: false, vertical: true)
                    SprinterMark(width: 150)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, Space.xxs)
                }
                .foregroundStyle(Color.paper)
                .padding(Space.md)
                .padding(.top, Space.xs)
                .background(Color.keyInk, in: .rect(cornerRadius: Radius.panel, style: .continuous))

                Text("Google keeps your lists to itself, so they come across as a Google Takeout export. Three steps, mostly waiting for Google's email.")
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 0) {
                    ImportStep(number: 1, title: "Choose what to export", isLast: false) {
                        Text("On Google Takeout, tap **Deselect all**, then tick **Saved** for your lists and **Maps (your places)** for starred places.")
                        SecondaryButton("Open Google Takeout", systemImage: "safari", trailingSymbol: "arrow.up.right", action: openTakeout)
                            .padding(.top, Space.xxs)
                    }
                    ImportStep(number: 2, title: "Export once, as a zip", isLast: false) {
                        Text("Tap **Next step**, then **Create export**. Google emails a link, usually within a few minutes. Save the zip to Files.")
                    }
                    ImportStep(number: 3, title: "Choose it here", isLast: true) {
                        Text("Pick the zip, the folder it unzips to, or the CSV and JSON files inside. If Google split it into parts, pick them all.")
                    }
                }

                Label {
                    Text("Sally reads the files on this iPhone. Import again whenever your lists change: places update, they never double up.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock")
                }
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)

                if importedCount > 0 {
                    NavigationLink {
                        ImportedPlacesView()
                    } label: {
                        LinkCard(
                            symbol: "bookmark.fill",
                            title: "\(importedCount.formatted()) places already imported",
                            detail: "See lists, remove a list"
                        )
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar {
                InkButton("Choose files", systemImage: "folder", action: choose)
            }
        }
    }
}

/// One step: its number in an ink disc with a line running down to the next, title and body
/// on the right.
private struct ImportStep<Content: View>: View {
    let number: Int
    let title: String
    let isLast: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            VStack(spacing: Space.xxs) {
                Text(number.formatted())
                    .lettering(.figure)
                    .foregroundStyle(Color.ground)
                    .frame(width: 40, height: 40)
                    .background(Color.textPrimary, in: .circle)
                    .accessibilityHidden(true)
                if !isLast {
                    Rectangle()
                        .fill(Color.ruleStrong)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                        .padding(.bottom, Space.xxs)
                }
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .lettering(.heading)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                content()
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, isLast ? 0 : Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(number): \(title)")
    }
}

#Preview("Import explainer") {
    NavigationStack {
        GoogleMapsImportView()
    }
    .environment(UserStore(inMemory: true))
    .environment(AppModel.shared)
}
