import DeviceActivity
import ManagedSettings

/// Lifts the Screen Time shield when the exam window ends, even if the app was
/// killed or the device rebooted. Target type: Device Activity Monitor Extension.
class NazahaMonitor: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == DeviceActivityName("nazaha.exam") else { return }
        ManagedSettingsStore(named: ManagedSettingsStore.Name("nazaha")).clearAllSettings()
        let d = UserDefaults(suiteName: "group.jo.nazaha")
        d?.set(false, forKey: "locked")
    }
}
