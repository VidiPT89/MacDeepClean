import SwiftUI

/// First launch: what the app does, what it never touches, and the request for Full Disk Access.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    private let lastStep = 2

    var body: some View {
        ZStack {
            Tokens.Palette.windowBackground.opacity(0.92).ignoresSafeArea()
            ModuleBackground(accent: Tokens.Palette.cyan).opacity(0.8)

            VStack(spacing: Tokens.Spacing.xl) {
                Group {
                    switch step {
                    case 0: welcome
                    case 1: promises
                    default: if model.needsHomeAccess { homeAccess } else { access }
                    }
                }
                .id(step)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                                  removal: .move(edge: .leading).combined(with: .opacity)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: Tokens.Spacing.s) {
                    ForEach(0...lastStep, id: \.self) { index in
                        Capsule()
                            .fill(index == step ? Tokens.Palette.cyan : Tokens.Palette.strokeStrong)
                            .frame(width: index == step ? Tokens.Spacing.xl : Tokens.Spacing.s, height: Tokens.Spacing.s)
                    }
                }
                .accessibilityHidden(true)

                HStack {
                    if step > 0 {
                        Button(L("Back")) { go(to: step - 1) }.buttonStyle(SecondaryButtonStyle())
                    }
                    Spacer()
                    if step < lastStep {
                        Button(L("Continue")) { go(to: step + 1) }
                            .buttonStyle(PrimaryButtonStyle())
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("onboardingContinue")
                    }
                }
            }
            .padding(Tokens.Spacing.xxl)
            .frame(maxWidth: Tokens.Size.onboarding.width, maxHeight: Tokens.Size.onboarding.height)
            .card(padding: 0)
            .padding(Tokens.Spacing.xl)
        }
        .onChange(of: model.hasFullDiskAccess) { _, granted in
            // The app notices on its own when access is granted, and moves on.
            if granted, step == lastStep {
                Haptics.success()
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    finish()
                }
            }
        }
        .accessibilityIdentifier("onboarding")
    }

    private func go(to newStep: Int) {
        withAnimation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion)) { step = newStep }
    }

    private func finish() {
        model.settings.onboardingDone = true
    }

    private var welcome: some View {
        VStack(spacing: Tokens.Spacing.l) {
            FloatingIllustration(symbol: "sparkles", accent: Tokens.Palette.cyan)
            Text(L("Welcome to MacDeepClean")).font(Tokens.Typography.title)
            Text(L("See what is filling your Mac, pick what goes, and get the space back."))
                .font(Tokens.Typography.heading).foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
                point("sparkles", AppModule.smartScan.accent, L("Smart Scan checks every safe category at once."))
                point("square.on.square.fill", AppModule.duplicates.accent, L("Find duplicates, large files and apps you no longer use."))
                point("chart.pie.fill", AppModule.diskMap.accent, L("A map of the disk shows where the space went."))
            }
        }
    }

    private var promises: some View {
        VStack(spacing: Tokens.Spacing.l) {
            FloatingIllustration(symbol: "checkmark.shield.fill", accent: Tokens.Palette.safe)
            Text(L("What it never touches")).font(Tokens.Typography.title)
            VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
                point("list.bullet.rectangle.fill", Tokens.Palette.safe, L("You always see the exact list and the total before anything is removed."))
                point("trash.fill", AppModule.trash.accent, L("Everything goes to the Trash first, so a cleanup can be undone."))
                point("lock.shield.fill", Tokens.Palette.personal, L("System files, photo and music libraries, Mail, Messages, keychains, iCloud Drive and password managers are off limits."))
                point("person.fill", Tokens.Palette.review, L("Your own files are never selected for you."))
                point("wifi.slash", Tokens.Palette.textSecondary, L("No accounts, no ads, no analytics. Nothing leaves your Mac."))
            }
        }
    }

    /// In the sandbox: the home folder has to be handed over before anything else can be read.
    private var homeAccess: some View {
        VStack(spacing: Tokens.Spacing.l) {
            FloatingIllustration(symbol: "folder.fill.badge.person.crop", accent: Tokens.Palette.cyan)
            Text(L("Let MacDeepClean see your home folder")).font(Tokens.Typography.title)
            Text(L("macOS lets this app look only where you allow. Choose your home folder once, and MacDeepClean can find what is taking up space. Nothing is removed without your confirmation."))
                .font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if model.isPreparingDemo {
                ProgressView(L("Preparing sample files…")).controlSize(.small)
            } else {
                Button(L("Choose Home Folder…")) { model.grantHomeAccess() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("chooseHomeFolder")
                Button(L("Explore with sample data")) {
                    Task {
                        await model.enterDemo()
                        finish()
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var access: some View {
        VStack(spacing: Tokens.Spacing.l) {
            AccessIllustration(granted: model.hasFullDiskAccess)
            Text(L("Full Disk Access")).font(Tokens.Typography.title)
            Text(model.hasFullDiskAccess
                 ? L("Access granted. Everything is ready.")
                 : L("macOS protects some folders, such as Mail downloads, Safari's cache and the Trash. Turn on MacDeepClean in System Settings so it can look there too."))
                .font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if model.isPreparingDemo {
                ProgressView(L("Preparing sample files…")).controlSize(.small)
            } else if !model.hasFullDiskAccess {
                Button(L("Open System Settings")) { FullDiskAccess.openSystemSettings() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("openFullDiskAccess")
                HStack(spacing: Tokens.Spacing.m) {
                    Button(L("Continue without access")) { finish() }
                        .buttonStyle(SecondaryButtonStyle())
                        .help(L("The app still works, with fewer locations covered."))
                        .accessibilityIdentifier("continueWithoutAccess")
                    Button(L("Explore with sample data")) {
                        Task {
                            await model.enterDemo()
                            finish()
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("exploreDemo")
                }
            } else {
                Button(L("Start")) { finish() }.buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func point(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.m) {
            IconBadge(symbol: symbol, color: color)
            Text(text).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: Tokens.Size.text)
        .accessibilityElement(children: .combine)
    }
}

/// A small picture of the row in System Settings, with its switch flipping on to show what to do.
private struct AccessIllustration: View {
    let granted: Bool
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image("Logo").resizable().frame(width: Tokens.Size.rowIcon + Tokens.Spacing.s, height: Tokens.Size.rowIcon + Tokens.Spacing.s)
            Text("MacDeepClean").font(Tokens.Typography.bodyStrong)
            Spacer()
            Capsule()
                .fill(on || granted ? Tokens.Palette.safe : Tokens.Palette.strokeStrong)
                .frame(width: Tokens.Size.switchTrack.width, height: Tokens.Size.switchTrack.height)
                .overlay(alignment: on || granted ? .trailing : .leading) {
                    Circle().fill(.white).padding(Tokens.Spacing.xxs).shadow(color: Tokens.Shadow.cardColor, radius: Tokens.Spacing.xxs, y: Tokens.Size.hairline)
                }
                .overlay {
                    if !granted, !reduceMotion {
                        Image(systemName: "cursorarrow")
                            .font(Tokens.Typography.heading)
                            .foregroundStyle(Tokens.Palette.textPrimary)
                            .offset(x: on ? 12 : 34, y: on ? 12 : 30)
                            .opacity(on ? 1 : 0.6)
                    }
                }
        }
        .padding(Tokens.Spacing.m)
        .frame(width: Tokens.Size.panel)
        .background { RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous).fill(Tokens.Palette.surfaceSunken) }
        .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous).strokeBorder(Tokens.Palette.stroke) }
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                withAnimation(Tokens.Motion.spring) { on.toggle() }
            }
        }
        .accessibilityHidden(true)
    }
}
