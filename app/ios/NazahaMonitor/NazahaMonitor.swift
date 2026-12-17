import DeviceActivity
import ManagedSettings

/// امتداد DeviceActivityMonitor: يرفع درع Screen Time عند نهاية وقت الامتحان،
/// حتى لو كان التطبيق مغلقاً أو الجهاز أُعيد تشغيله.
/// يُضاف في Xcode كـ Target من نوع "Device Activity Monitor Extension" باسم NazahaMonitor.
class NazahaMonitor: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == DeviceActivityName("nazaha.exam") else { return }
        ManagedSettingsStore(named: ManagedSettingsStore.Name("nazaha")).clearAllSettings()
        let d = UserDefaults(suiteName: "group.jo.nazaha")
        d?.set(false, forKey: "locked")
    }
}
