import SwiftUI

struct OnboardingView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            FTBrand()
            Text("开启划词翻译").font(.title.bold())
            Text("在系统设置的「辅助功能」中允许 FastTranslate，即可读取选中文字并在光标旁显示翻译或工具条。")
            Text("自动翻译时，选中文字会发给所选服务。仅对允许复制取词的应用，在你点击工具条时尝试复制并还原剪贴板。")
                .foregroundStyle(.secondary).font(.callout)
            Spacer(minLength: 0)
            HStack {
                Button("先用文本翻译") {
                    NSApp.keyWindow?.close()
                    (NSApp.delegate as? AppDelegate)?.openManualTranslation()
                }
                Spacer()
                Button("打开辅助功能设置") {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .lineSpacing(3)
        .padding(24)
        .frame(width: 456, height: 330)
        .background(Color.ftCanvas)
    }
}
