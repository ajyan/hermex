import SwiftUI
import UIKit

@MainActor struct BotDelegatedWorkView: View {
    let work: BotDelegatedWork
    @Environment(\.dismiss) private var dismiss
    @State private var interruptAction: BotDelegatedWork.InterruptAction?

    var body: some View {
        NavigationStack {
            HXList {
                if let error = work.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(AppFont.footnote())
                            .foregroundStyle(Color.hxTextSecondary)
                    }
                }

                if work.workers.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("No active workers", systemImage: "person.2")
                        } description: {
                            Text(work.isRefreshing
                                 ? "Refreshing delegated work…"
                                 : "Workers appear here while this bot has delegated work in progress.")
                        }
                    }
                } else {
                    Section {
                        ForEach(work.workers) { worker in
                            workerRow(worker)
                        }
                    } header: {
                        HXSectionHeader(title: String(localized: "Active workers")).hxListSectionHeader(gutter: 0)
                    } footer: {
                        if work.omittedWorkerCount > 0 {
                            Text("Showing the first \(BotDelegatedWork.maximumWorkers) workers. \(work.omittedWorkerCount) more are active.")
                        } else {
                            Text("Tails load only when requested and are limited to 16 KB.")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle(String(localized: "Delegated work"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await work.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(work.isRefreshing)
                    .accessibilityLabel("Refresh delegated work")
                }
            }
            .refreshable { await work.refresh() }
            .confirmationDialog(
                interruptTitle,
                isPresented: Binding(
                    get: { interruptAction != nil },
                    set: { if !$0 { interruptAction = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let action = interruptAction {
                    Button("Interrupt worker", role: .destructive) {
                        interruptAction = nil
                        Task { await work.interrupt(action) }
                    }
                }
            } message: {
                Text("This stops this delegated worker now. Atlas cannot resume it. The parent and sibling workers keep running.")
            }
        }
    }

    private var interruptTitle: String {
        guard let identity = interruptAction?.worker,
              let worker = work.workers.first(where: { $0.identity == identity }) else {
            return String(localized: "Interrupt this worker?")
        }
        return String(localized: "Interrupt “\(worker.goal)”?")
    }

    @ViewBuilder
    private func workerRow(_ worker: BotDelegatedWorker) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(worker.goal)
                    .font(AppFont.body(weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(worker.status.localizedUppercase)
                    .font(AppFont.caption2(weight: .bold))
                    .foregroundStyle(Color.hxTextSecondary)
            }

            HStack(spacing: 6) {
                if let model = worker.model {
                    Label(model, systemImage: "cpu")
                }
                if let tool = worker.lastTool {
                    Label(tool, systemImage: "hammer")
                } else if let count = worker.toolCount {
                    Label("\(count) tools", systemImage: "hammer")
                }
            }
            .font(AppFont.caption())
            .foregroundStyle(Color.hxTextSecondary)
            .lineLimit(1)

            if work.loadingTail == worker.identity {
                Text("Loading tail…")
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
            } else if let tail = work.tail, tail.worker == worker.identity {
                tailView(tail)
            }

            HStack(spacing: 12) {
                Button(work.tail?.worker == worker.identity ? "Hide tail" : "Show tail") {
                    if work.tail?.worker == worker.identity {
                        work.hideTail()
                    } else {
                        Task { await work.loadTail(for: worker) }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(work.loadingTail != nil || work.interruptingWorker != nil)

                Spacer()

                if work.interruptedWorker == worker.identity {
                    Label("Interrupt sent", systemImage: "stop.circle")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(Color.hxTextSecondary)
                } else {
                    Button("Interrupt", role: .destructive) {
                        interruptAction = work.prepareInterrupt(worker)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!worker.canInterrupt || work.interruptingWorker != nil)
                }
            }
        }
        .padding(.leading, CGFloat(min(worker.depth, 4)) * 16)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func tailView(_ tail: BotDelegatedTail) -> some View {
        if tail.available {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.vertical) {
                    Text(tail.text.isEmpty ? String(localized: "No output yet.") : tail.text)
                        .font(AppFont.mono(style: .caption))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                if tail.truncated {
                    Label("Showing the latest 16 KB", systemImage: "scissors")
                        .font(AppFont.caption2())
                        .foregroundStyle(Color.hxTextSecondary)
                }
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
        } else {
            Text("Live output is no longer available for this worker.")
                .font(AppFont.caption())
                .foregroundStyle(Color.hxTextSecondary)
        }
    }
}

/// A durable, non-user-authored timeline row. The compact card is driven only
/// by typed display metadata; the sheet preserves the host's report verbatim.
struct BotDelegationCompletionCard: View {
    let completion: BotDelegationCompletion
    @State private var showingResults = false

    var body: some View {
        Button { showingResults = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: completion.hasFailures ? "exclamationmark.triangle.fill" : "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(iconColor)
                        .frame(width: 28, height: 28)
                        .background(iconColor.opacity(0.14), in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(AppFont.subheadline(weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(summary)
                            .font(AppFont.caption())
                            .foregroundStyle(Color.hxTextSecondary)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.forward")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 6)
                }

                HStack(spacing: 8) {
                    if let delegationID = completion.delegationID {
                        Text(delegationID)
                            .font(AppFont.mono(style: .caption2))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    Text("View results")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(.tint)
                }
                .padding(.top, 9)
                .overlay(alignment: .top) { Divider() }
            }
            .padding(12)
            .contentShape(RoundedRectangle(cornerRadius: HXRadius.lg, style: .continuous))
            .hxCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(summary)")
        .accessibilityHint("Opens the complete delegated work report.")
        .sheet(isPresented: $showingResults) {
            BotDelegationResultsSheet(completion: completion)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var title: String {
        if completion.taskCount == 1 {
            return completion.hasFailures
                ? String(localized: "1 worker finished")
                : String(localized: "1 worker completed")
        }
        return completion.hasFailures
            ? String(localized: "\(completion.taskCount) workers finished")
            : String(localized: "\(completion.taskCount) workers completed")
    }

    private var summary: String {
        var parts: [String] = []
        if completion.completedCount > 0 {
            parts.append(completion.completedCount == 1
                         ? String(localized: "1 succeeded")
                         : String(localized: "\(completion.completedCount) succeeded"))
        }
        if completion.failedCount > 0 {
            parts.append(completion.failedCount == 1
                         ? String(localized: "1 failed")
                         : String(localized: "\(completion.failedCount) failed"))
        }
        if let duration = completion.durationSeconds {
            parts.append(Duration.seconds(duration).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)
            ))
        }
        return parts.joined(separator: " · ")
    }

    private var iconColor: Color { completion.hasFailures ? .hxWarning : .hxSuccess }
}

struct BotDelegationResultsSheet: View {
    let completion: BotDelegationCompletion
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppHaptics.isEnabledKey) private var isHapticsEnabled = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label {
                        Text(summary)
                    } icon: {
                        Image(systemName: completion.hasFailures
                              ? "exclamationmark.triangle.fill"
                              : "checkmark.circle.fill")
                            .foregroundStyle(completion.hasFailures ? .hxWarning : .hxSuccess)
                    }
                    .font(AppFont.subheadline(weight: .semibold))

                    if let delegationID = completion.delegationID {
                        Text(delegationID)
                            .font(AppFont.mono(style: .caption))
                            .foregroundStyle(Color.hxTextSecondary)
                            .textSelection(.enabled)
                    }

                    Divider()

                    if completion.report.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView {
                            Label("No report", systemImage: "doc.text")
                        } description: {
                            Text("Hermes recorded this completion without a result body.")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        MarkdownRenderer(content: completion.report)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle(String(localized: "Delegated work"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = completion.report
                        ChatHaptics.copied(isEnabled: isHapticsEnabled)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy")
                    .disabled(completion.report.isEmpty)
                }
            }
        }
        .transcriptLinks()
    }

    private var summary: String {
        var parts: [String] = []
        if completion.completedCount > 0 {
            parts.append(completion.completedCount == 1
                         ? String(localized: "1 succeeded")
                         : String(localized: "\(completion.completedCount) succeeded"))
        }
        if completion.failedCount > 0 {
            parts.append(completion.failedCount == 1
                         ? String(localized: "1 failed")
                         : String(localized: "\(completion.failedCount) failed"))
        }
        if let duration = completion.durationSeconds {
            parts.append(Duration.seconds(duration).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)
            ))
        }
        return parts.joined(separator: " · ")
    }
}
