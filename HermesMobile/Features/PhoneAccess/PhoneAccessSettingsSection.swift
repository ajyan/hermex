import SwiftUI

/// Settings → Phone access: what this server's agent may use on this phone, and every alarm it has set, each
/// with a way to cancel it. Turning a switch on asks iOS right away, so the question doesn't come up mid-chat.
struct PhoneAccessSettingsSection: View {
    let server: URL
    var alarms: any PhoneAlarmSetting = PhoneAlarms.shared
    var location: any PhoneLocating = PhoneLocation()

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var alarmsOn = false
    @State private var locationOn = false
    @State private var records: [PhoneAlarmRecord] = []
    @State private var problem: String?

    private var settings: PhoneAccessSettings { PhoneAccessSettings(server: server) }

    var body: some View {
        Group {
            SettingsToggleRow(title: "Alarms & Timers", systemImage: "alarm", isOn: binding(.alarms))
            SettingsFootnote("Atlas can set alarms you ask for while this app is open. They ring through Silent mode and Focus.")

            ForEach(records) { record in
                SettingsDivider()
                PhoneAlarmRow(record: record) { cancel(record) }
            }

            SettingsDivider()

            SettingsToggleRow(title: "Location", systemImage: "location", isOn: binding(.location))
            SettingsFootnote("Read once, when a question needs it. The answer stays in that chat on your server.")

            if let problem {
                SettingsErrorFootnote(problem)
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in
            // An alarm may have rung, or its permission changed, while the app was away.
            if phase == .active { refresh() }
        }
    }

    private func refresh() {
        alarmsOn = settings.isOn(.alarms)
        locationOn = settings.isOn(.location)
        do {
            records = try alarms.records()
        } catch {
            problem = "Couldn't read the alarms on this phone."
        }
    }

    private func binding(_ capability: PhoneAccessSettings.Capability) -> Binding<Bool> {
        Binding(
            get: { capability == .alarms ? alarmsOn : locationOn },
            set: { isOn in
                show(capability, isOn)
                problem = nil
                guard isOn else {
                    settings.set(capability, false)
                    return
                }
                Task { await turnOn(capability) }
            }
        )
    }

    private func turnOn(_ capability: PhoneAccessSettings.Capability) async {
        do {
            switch capability {
            case .alarms: try await alarms.requestAccess()
            case .location: try await location.requestAccess()
            }
            // He may have switched it back off while iOS was asking.
            let stillOn = capability == .alarms ? alarmsOn : locationOn
            settings.set(capability, stillOn)
        } catch {
            show(capability, false)
            problem = error.localizedDescription
        }
    }

    private func show(_ capability: PhoneAccessSettings.Capability, _ isOn: Bool) {
        switch capability {
        case .alarms: alarmsOn = isOn
        case .location: locationOn = isOn
        }
    }

    private func cancel(_ record: PhoneAlarmRecord) {
        do {
            try alarms.cancel(id: record.id)
            problem = nil
        } catch {
            problem = "Couldn't cancel \(record.label)."
        }
        withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { refresh() }
    }
}

private struct PhoneAlarmRow: View {
    let record: PhoneAlarmRecord
    let onCancel: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HXSpace.sm))
            : AnyLayout(HStackLayout(spacing: HXSpace.md))
        layout {
            VStack(alignment: .leading, spacing: HXSpace.xxs) {
                Text(record.label)
                    .font(AppFont.body())
                    .foregroundStyle(Color.hxTextPrimary)
                Text(record.summary())
                    .font(AppFont.caption())
                    .foregroundStyle(.hxSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Cancel", action: onCancel)
                .buttonStyle(.hxSecondary)
                .fixedSize()
                .accessibilityLabel("Cancel \(record.label)")
        }
        .frame(minHeight: HXSpace.row)
    }
}
