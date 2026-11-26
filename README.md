# GTA6SubDub (iOS 18+)

Native iOS App (Swift / SwiftUI) สำหรับแปลซับไตเติลเกม GTA 6 แบบเรียลไทม์และพากย์เสียงภาษาไทยขณะเล่นผ่าน **PS Remote Play** บนเครื่องเดียวกัน

## โครงสร้างโปรเจกต์

- `GTA6SubDubApp/` — Main App (SwiftUI):
  - `ContentView.swift` — หน้าตั้งค่า API Key (Gemini, ElevenLabs, Voice ID) + ปุ่มเปิด PiP และ Broadcast
  - `PiPSubtitleManager.swift` — ระบบ Picture-in-Picture (`AVPictureInPictureController` + `AVSampleBufferDisplayLayer`) เรนเดอร์ซับไตเติลภาษาไทยลอยทับหน้าจอ
  - `BroadcastPickerView.swift` — ตัวเลือกเริ่มจับภาพหน้าจอ (`RPSystemBroadcastPickerView`)
- `BroadcastUpload/` — ReplayKit Broadcast Upload Extension:
  - `SampleHandler.swift` — รับเฟรมที่ ~1.5 fps, ครอป/โฟกัส 25% ล่างของจอ, ใช้ Apple Vision (`VNRecognizeTextRequest`) อ่านซับอังกฤษ + Deduplicate ข้อความซ้ำ ก่อนส่งแปลและพากย์เสียง
- `Shared/` — โค้ดที่ใช้ร่วมกันระหว่าง Main App และ Extension:
  - `AppGroupStore.swift` — แชร์ค่าตั้งค่าและซับไตเติลล่าสุดผ่าน App Group (`group.com.gta6subdub.shared`) และ Darwin Notification
  - `AudioSessionManager.swift` — ตั้งค่า `AVAudioSession` เป็น `.playback` พร้อม `[.mixWithOthers, .duckOthers]`
  - `GeminiClient.swift` — เรียก Gemini API (`gemini-2.5-flash` หรือโมเดลที่ตั้งไว้) แปลเป็นภาษาพูดสตรีท/แสลง
  - `ElevenLabsClient.swift` — เรียก ElevenLabs TTS (`eleven_flash_v2_5`) และเล่นเสียงออกลำโพงทันทีด้วย `AVAudioPlayer`
- `project.yml` — ไฟล์ตั้งค่า XcodeGen สำหรับสร้าง `GTA6SubDub.xcodeproj`
- `.github/workflows/build-ipa.yml` — GitHub Actions สำหรับ Build `GTA6SubDub-unsigned.ipa` บน `macos-latest`

## วิธี Build Unsigned `.ipa` ผ่าน GitHub Actions

1. นำโฟลเดอร์ `GTA6SubDub/` นี้ไปสร้างเป็น GitHub Repository (หรือ push ขึ้น branch `main`)
2. เปิดแท็บ **Actions** บน GitHub แล้วรัน workflow **Build Unsigned IPA**
3. ดาวน์โหลด Artifact ชื่อ `GTA6SubDub-unsigned-ipa` (`GTA6SubDub-unsigned.ipa`)
4. นำไฟล์ `.ipa` ไป Sign และติดตั้งลง iPhone ผ่าน **AltStore** หรือ **SideStore** (เลือก Keep/Register App Extensions เมื่อถูกถาม เพื่อให้ Broadcast Upload Extension ทำงานได้)
