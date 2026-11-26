import SwiftUI

struct ContentView: View {
    @StateObject private var pipManager = PiPSubtitleManager()

    @State private var geminiAPIKey: String = AppGroupStore.shared.geminiAPIKey
    @State private var geminiModel: String = AppGroupStore.shared.geminiModel
    @State private var elevenLabsAPIKey: String = AppGroupStore.shared.elevenLabsAPIKey
    @State private var elevenLabsVoiceID: String = AppGroupStore.shared.elevenLabsVoiceID
    @State private var autoDubEnabled: Bool = AppGroupStore.shared.autoDubEnabled
    @State private var showSavedToast = false

    var body: some View {
        NavigationStack {
            Form {
                Section("หน้าต่างซับไตเติลลอย (Picture-in-Picture)") {
                    VStack(spacing: 12) {
                        PiPHostLayerView(displayLayer: pipManager.displayLayer)
                            .frame(height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                            )

                        if !pipManager.currentEnglishText.isEmpty {
                            Text("EN: \(pipManager.currentEnglishText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button {
                            pipManager.togglePiP()
                        } label: {
                            Label(
                                pipManager.isPiPActive ? "ปิดหน้าต่าง PiP" : "เปิดหน้าต่างซับไตเติล (PiP)",
                                systemImage: pipManager.isPiPActive ? "pip.exit" : "pip.enter"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!pipManager.isPiPSupported)
                    }
                    .padding(.vertical, 4)
                }

                Section("บันทึกหน้าจอ (ReplayKit Broadcast)") {
                    HStack(spacing: 16) {
                        BroadcastPickerView()
                            .frame(width: 56, height: 56)
                            .background(Color.accentColor.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("แตะไอคอนด้านซ้ายเพื่อเริ่ม/หยุดจับภาพหน้าจอ")
                                .font(.subheadline.weight(.semibold))
                            Text("สถานะ: \(pipManager.broadcastStatus)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("ตั้งค่า API (บันทึกลง App Group)") {
                    SecureField("Gemini API Key", text: $geminiAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Gemini Model (เช่น gemini-2.5-flash)", text: $geminiModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("ElevenLabs API Key", text: $elevenLabsAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("ElevenLabs Voice ID", text: $elevenLabsVoiceID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Toggle("พากย์เสียงภาษาไทยอัตโนมัติ (ElevenLabs)", isOn: $autoDubEnabled)

                    Button {
                        saveSettings()
                    } label: {
                        HStack {
                            Spacer()
                            Text(showSavedToast ? "บันทึกเรียบร้อยแล้ว ✓" : "บันทึกการตั้งค่า")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .tint(showSavedToast ? .green : .accentColor)
                }

                Section("วิธีใช้งานกับ PS Remote Play") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. กรอก Gemini Key, ElevenLabs Key และ Voice ID แล้วกดบันทึก")
                        Text("2. กด 'เปิดหน้าต่างซับไตเติล (PiP)'")
                        Text("3. กดปุ่ม Broadcast ด้านบนแล้วเลือก GTA6SubDub -> Start Broadcast")
                        Text("4. สลับไปเปิดแอป PS Remote Play และเปิดซับไตเติลภาษาอังกฤษในเกม")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("GTA 6 Sub & Dub")
            .onAppear {
                AudioSessionManager.configurePlaybackSession()
                pipManager.refreshFromAppGroup()
            }
        }
    }

    private func saveSettings() {
        let store = AppGroupStore.shared
        store.geminiAPIKey = geminiAPIKey
        store.geminiModel = geminiModel
        store.elevenLabsAPIKey = elevenLabsAPIKey
        store.elevenLabsVoiceID = elevenLabsVoiceID
        store.autoDubEnabled = autoDubEnabled

        withAnimation {
            showSavedToast = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation {
                showSavedToast = false
            }
        }
    }
}
