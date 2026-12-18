import CleanCore
import SwiftUI

/// Before anything is removed: the exact list, the total, and a clear button to go ahead.
struct ConfirmCleanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: CleanRequest

    @State private var touchesICloud = false

    private var accent: Color { request.isPermanent ? Tokens.Palette.danger : request.module.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.l) {
            HStack(spacing: Tokens.Spacing.m) {
                IconBadge(symbol: request.isPermanent ? "trash.slash.fill" : "trash.fill", color: accent, size: Tokens.Size.headerIcon)
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                    Text(title).font(Tokens.Typography.heading)
                    Text(request.isPermanent
                         ? L("These items will be deleted for good. This cannot be undone.")
                         : L("They are moved to the Trash, where you can still get them back."))
                        .font(Tokens.Typography.body)
                        .foregroundStyle(request.isPermanent ? Tokens.Palette.danger : Tokens.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            List(request.items) { item in
                HStack(spacing: Tokens.Spacing.s) {
                    Image(nsImage: AppIcons.icon(for: item)).resizable()
                        .frame(width: Tokens.Size.sidebarIcon, height: Tokens.Size.sidebarIcon)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.displayName).font(Tokens.Typography.body).lineLimit(1).truncationMode(.middle)
                        Text(Fmt.path(item.url)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                            .lineLimit(1).truncationMode(.head)
                    }
                    Spacer()
                    Text(Fmt.bytes(item.size)).font(Tokens.Typography.smallNumber).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous).strokeBorder(Tokens.Palette.stroke) }
            .accessibilityIdentifier("confirmList")

            if touchesICloud {
                InfoBanner(symbol: "icloud.fill",
                           text: L("Some of these files are kept in iCloud. Moving them to the Trash here removes them from your other devices too."))
            }

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                    Text(L("Total")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.s) {
                        Text(Fmt.bytes(request.totalBytes)).font(Tokens.Typography.number).monospacedDigit()
                            .accessibilityIdentifier("confirmTotal")
                        Text(Fmt.items(request.items.count)).font(Tokens.Typography.caption)
                            .foregroundStyle(Tokens.Palette.textSecondary).monospacedDigit()
                    }
                }
                Spacer()
                Button(L("Cancel")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("cancelClean")
                Button(request.isPermanent ? L("Delete Permanently") : L("Move to Trash")) { model.confirmClean() }
                    .buttonStyle(PrimaryButtonStyle(tint: accent, isDestructive: request.isPermanent))
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("confirmClean")
            }
        }
        .padding(Tokens.Spacing.xl)
        .frame(width: Tokens.Size.sheet.width, height: Tokens.Size.sheet.height)
        .task {
            guard !request.isPermanent, !model.isDemo else { return }
            let urls = request.items.filter { $0.safety == .personal }.prefix(500).map(\.url)
            touchesICloud = await Task.detached {
                urls.contains { (try? $0.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true }
            }.value
        }
    }

    private var title: String {
        let count = request.items.count
        if request.isPermanent {
            return count == 1 ? L("Delete 1 item from the Trash?") : L("Delete %lld items from the Trash?", count)
        }
        if request.module == .uninstaller, let app = request.items.first(where: { $0.category == .application }) {
            return L("Uninstall %@?", app.group)
        }
        return count == 1 ? L("Move 1 item to the Trash?") : L("Move %lld items to the Trash?", count)
    }
}

/// The cleanup itself, then its result: what was freed, the disk before and after, and where the items went.
struct CleanResultOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let run: CleanRun
    @State private var shownBytes: Int64 = 0
    @State private var showsProblems = false

    private var accent: Color { run.request.module.accent }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(reduceTransparency ? AnyShapeStyle(Tokens.Palette.windowBackground) : AnyShapeStyle(.ultraThinMaterial))
                .ignoresSafeArea()
            VStack(spacing: Tokens.Spacing.l) {
                SweepAnimation(fraction: run.fraction, finished: run.isFinished, accent: accent,
                               isPermanent: run.request.isPermanent)
                if let report = run.report {
                    finished(report)
                } else {
                    Text(L("Cleaning…")).font(Tokens.Typography.title)
                    Text(L("%lld of %lld", run.done, run.total)).font(Tokens.Typography.body).monospacedDigit()
                        .foregroundStyle(Tokens.Palette.textSecondary)
                }
            }
            .padding(Tokens.Spacing.xxl)
            .frame(maxWidth: Tokens.Size.wideText)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cleanOverlay")
    }

    @ViewBuilder
    private func finished(_ report: CleanReport) -> some View {
        VStack(spacing: Tokens.Spacing.xs) {
            ByteCounter(value: shownBytes, font: Tokens.Typography.hero)
                .foregroundStyle(Tokens.Palette.brandGradient)
                .accessibilityIdentifier("cleanedBytes")
            Text(run.request.isPermanent ? L("deleted for good") : L("moved to the Trash"))
                .font(Tokens.Typography.heading).foregroundStyle(Tokens.Palette.textSecondary)
            Text(Fmt.items(report.removedCount)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                .accessibilityIdentifier("cleanedCount")
        }
        .onAppear { shownBytes = report.bytesFreed }

        if run.diskTotal > 0, !model.isDemo, report.bytesFreed > 0 {
            DiskBeforeAfter(total: run.diskTotal, before: run.diskUsedBefore, after: max(0, run.diskUsedBefore - report.bytesFreed),
                            afterLabel: run.request.isPermanent ? L("Now") : L("After emptying the Trash"), accent: accent)
        }

        if !run.request.isPermanent, report.removedCount > 0 {
            Text(L("Nothing is gone yet: the items are in the Trash and can still be put back. The space is released when you empty it."))
                .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }

        if report.notRemovedCount > 0 {
            DisclosureGroup(isExpanded: $showsProblems) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                        ForEach(report.outcomes.filter { $0.result != .removed }, id: \.item.id) { outcome in
                            HStack(alignment: .firstTextBaseline) {
                                Text(outcome.item.name).font(Tokens.Typography.caption).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(reason(outcome.result)).font(Tokens.Typography.caption)
                                    .foregroundStyle(Tokens.Palette.textSecondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: Tokens.Size.noteHeight)
            } label: {
                Label(report.notRemovedCount == 1 ? L("1 item was left where it was") : L("%lld items were left where they were", report.notRemovedCount),
                      systemImage: "shield.lefthalf.filled")
                    .font(Tokens.Typography.captionStrong)
                    .foregroundStyle(Tokens.Palette.review)
            }
            .accessibilityIdentifier("notRemoved")
        }

        HStack(spacing: Tokens.Spacing.m) {
            if !run.request.isPermanent, report.removedCount > 0 {
                Button { model.openTrash() } label: { Label(L("Open Trash"), systemImage: "trash") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("openTrash")
            }
            Button(L("Done")) { model.dismissCleanResult() }
                .buttonStyle(PrimaryButtonStyle(tint: accent))
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("cleanDone")
        }
        .padding(.top, Tokens.Spacing.s)
    }

    private func reason(_ result: CleanOutcome.Result) -> String {
        switch result {
        case .removed: ""
        case .refused(let refusal): refusal.title
        case .failed(let message): message
        case .skipped: L("Stopped before reaching it")
        }
    }
}

private struct DiskBeforeAfter: View {
    let total: Int64
    let before: Int64
    let after: Int64
    let afterLabel: String
    let accent: Color
    @State private var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Tokens.Spacing.s) {
            bar(L("Before"), used: before, fraction: Double(before) / Double(total), color: Tokens.Palette.textTertiary)
            bar(afterLabel, used: after, fraction: Double(animated ? after : before) / Double(total), color: accent)
        }
        .card(padding: Tokens.Spacing.m)
        .onAppear {
            withAnimation(Tokens.Motion.adaptive(.easeInOut(duration: Tokens.Motion.slow).delay(Tokens.Motion.medium), reduceMotion: reduceMotion)) {
                animated = true
            }
        }
    }

    private func bar(_ label: String, used: Int64, fraction: Double, color: Color) -> some View {
        HStack(spacing: Tokens.Spacing.m) {
            Text(label).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                .frame(width: Tokens.Size.columnLabel, alignment: .leading)
            SizeBar(fraction: fraction, color: color)
            Text(L("%@ used", Fmt.bytes(used))).font(Tokens.Typography.caption).monospacedDigit()
                .frame(width: Tokens.Size.columnTotal, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
