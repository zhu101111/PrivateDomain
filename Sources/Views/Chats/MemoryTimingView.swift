import SwiftUI

struct MemoryTimingView: View {
    @Binding var first: Int?
    @Binding var interval: Int

    var body: some View {
        Group {
            Stepper("首次提取 · 第 \(first ?? interval) 轮", value: Binding(
                get: { first ?? interval }, set: { first = $0 }
            ), in: 1...500)
            Stepper("后续每 \(interval) 轮提取", value: Binding(
                get: { interval }, set: { value in
                    if first == nil { first = interval }
                    interval = value
                }
            ), in: 1...500)
        }
    }
}
