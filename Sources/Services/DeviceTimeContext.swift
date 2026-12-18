import Foundation

/// Request-only context. Send the local UTC offset without a city or location identifier.
enum DeviceTimeContext {
    static func prompt(at date: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd EEEE HH:mm:ss 'UTC'xxx"
        return """
        [设备当前时间] \(formatter.string(from: date))
        现实中的“现在、今天、昨天、明天”以本轮设备时间为准。询问当前时间时直接回答，无需联网查时。虚构情节沿用剧情时间，勿主动报时。
        """
    }
}
