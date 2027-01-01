import CoreAudio
import XCTest
@testable import FastTranslate

final class MicrophoneSelectionTests: XCTestCase {
    func testPreferComputerAndRequireExplicitContinuitySelection() {
        let phone = MicrophoneDevice(id: "phone", name: "A", transport: kAudioDeviceTransportTypeContinuityCaptureWired)
        let wireless = MicrophoneDevice(id: "wireless", name: "B", transport: kAudioDeviceTransportTypeContinuityCaptureWireless)
        let computer = MicrophoneDevice(id: "mac", name: "C", transport: kAudioDeviceTransportTypeBuiltIn)
        let usb = MicrophoneDevice(id: "usb", name: "D", transport: kAudioDeviceTransportTypeUSB)
        let all = [phone, wireless, usb, computer]
        XCTAssertEqual(MicrophoneDevice.preferredUID(in: all, configured: ""), "mac")
        XCTAssertEqual(MicrophoneDevice.preferredUID(in: all, configured: "missing"), "mac")
        XCTAssertEqual(MicrophoneDevice.preferredUID(in: all, configured: "usb"), "usb")
        XCTAssertEqual(MicrophoneDevice.preferredUID(in: [phone, wireless], configured: ""), "")
        XCTAssertEqual(MicrophoneDevice.preferredUID(in: all, configured: "phone"), "phone")
    }
}
